// Included in Tweak.xm. Read-only sampling; no process signals or task ports.
typedef int (*PGListAll)(void *,int);
typedef int (*PGRUsage)(int,int,void *);
typedef int (*PGName)(int,void *,uint32_t);
// Stable Darwin rusage_info_v0 ABI (RUSAGE_INFO_V0 == 0).
typedef struct { uint8_t uuid[16]; uint64_t user,system,pkgWake,intrWake,pageins,wired,resident,footprint,start,exitTime; } PGUsageV0;
static dispatch_source_t pgTimer;
static NSMutableDictionary *pgPrevious;
static double pgPreviousTick;
static NSString *PGSnapshotStatus=@"Collecting baseline";
static void PGPublish(NSArray *rows,NSString *state,NSUInteger count,NSUInteger denied,double total) {
 NSDictionary *snap=@{@"rows":rows,@"status":state,@"count":@(count),@"denied":@(denied),@"total":@(total),@"date":@([NSDate date].timeIntervalSince1970),@"thermal":@((NSInteger)NSProcessInfo.processInfo.thermalState)};
 CFPreferencesSetAppValue(CFSTR("Latest"),(__bridge CFDictionaryRef)snap,SnapshotDomain);
 CFPreferencesAppSynchronize(SnapshotDomain);
 notify_post("com.nextsolution.processguard.sample");
}
static void PGSample(void) {
 @autoreleasepool {
 CFPreferencesAppSynchronize(Domain);
 NSDictionary *cfg=CFBridgingRelease(CFPreferencesCopyMultiple(NULL,Domain,kCFPreferencesCurrentUser,kCFPreferencesAnyHost)) ?: @{};
 if(cfg[@"Enabled"] && ![cfg[@"Enabled"] boolValue]){
 if(pgPreviousTick!=0)PGPublish(@[],@"Disabled",0,0,0);
 pgPrevious=nil;pgPreviousTick=0;return;
 }
 static PGListAll list;static PGRUsage usage;static PGName getName;static dispatch_once_t once;
 dispatch_once(&once,^{list=(PGListAll)dlsym(RTLD_DEFAULT,"proc_listallpids");usage=(PGRUsage)dlsym(RTLD_DEFAULT,"proc_pid_rusage");getName=(PGName)dlsym(RTLD_DEFAULT,"proc_name");});
 double now=PGNow(),dt=now-pgPreviousTick,total=0;
 NSMutableDictionary *next=[NSMutableDictionary dictionary];
 NSMutableArray *rows=[NSMutableArray array];
 NSUInteger count=0,denied=0;NSString *state=@"Sampling";
 double threshold=MAX(1,MIN(600,[(cfg[@"CPUThreshold"] ?: @30) doubleValue]));
 double minDuration=MAX(5,MIN(3600,[(cfg[@"MinimumDuration"] ?: @60) doubleValue]));
 double cooldown=MAX(15,[(cfg[@"Cooldown"] ?: @300) doubleValue]);
 BOOL monitor=cfg[@"MonitorCPU"]?[cfg[@"MonitorCPU"] boolValue]:YES;
 mach_timebase_info_data_t tb={0};mach_timebase_info(&tb);uint64_t machNow=mach_absolute_time();
 if(!list || !usage || !getName){state=@"Process APIs unavailable";}
 else {
 int capacity=MIN(16384,MAX(1024,list(NULL,0)+256));
 int *pids=(int *)calloc((size_t)capacity,sizeof(int));
 if(!pids){state=@"Allocation failed";}
 else {
 int n=list(pids,capacity*(int)sizeof(int));
 if(n<=0)state=@"Process enumeration denied or empty";
 for(int j=0;j<MIN(n,capacity);j++){
 int pid=pids[j];if(pid<=0)continue;count++;
 PGUsageV0 ri={0};if(usage(pid,0,&ri)!=0){denied++;continue;}
 NSNumber *key=@(pid);NSDictionary *old=pgPrevious[key];
 uint64_t cpuTime=ri.user+ri.system;
 BOOL same=old && [old[@"start"] unsignedLongLongValue]==ri.start;
 NSString *proc=same?old[@"name"]:nil;
 if(!proc){char buf[256]={0};if(getName(pid,buf,sizeof(buf))>0){buf[sizeof(buf)-1]=0;proc=[NSString stringWithUTF8String:buf];}if(!proc.length)proc=[NSString stringWithFormat:@"PID %d",pid];}
 double pct=0,high=0;
 BOOL valid=same && dt>=1 && dt<=20 && cpuTime >= [old[@"time"] unsignedLongLongValue];
 if(valid){
 pct=100.0*(double)(cpuTime-[old[@"time"] unsignedLongLongValue])/(dt*1e9);
 pct=MAX(0,MIN(pct,100.0*NSProcessInfo.processInfo.processorCount));
 if(monitor && pct>=threshold){high=dt;if([old[@"threshold"] doubleValue]==threshold)high+=[old[@"high"] doubleValue];}
 total+=pct;
 }
 double uptime=0;if(ri.start && machNow>=ri.start && tb.denom)uptime=(double)(machNow-ri.start)*(double)tb.numer/(double)tb.denom/1e9;
 [rows addObject:[@{@"name":proc,@"pid":key,@"cpu":@(pct),@"duration":@(high),@"uptime":@(uptime),@"valid":@(valid)} mutableCopy]];
 next[key]=@{@"start":@(ri.start),@"time":@(cpuTime),@"name":proc,@"high":@(high),@"threshold":@(threshold)};
 }
 free(pids);
 if(n>0 && next.count==0)state=@"CPU counters inaccessible";
 else if(n>0 && (pgPreviousTick==0 || dt>20))state=@"Collecting baseline";
 }
 }
 pgPrevious=next;pgPreviousTick=now;
 [rows sortUsingComparator:^NSComparisonResult(NSDictionary *x,NSDictionary *y){return [y[@"cpu"] compare:x[@"cpu"]];}];
 NSMutableArray *eligible=[NSMutableArray array];
 for(NSMutableDictionary *row in rows){
 row[@"share"]=@(total>0?100.0*[row[@"cpu"] doubleValue]/total:0);
 if(monitor && [row[@"valid"] boolValue] && [row[@"duration"] doubleValue]>=minDuration)[eligible addObject:[row copy]];
 }
 PGPublish(rows,state,count,denied,total);
 if(!eligible.count)return;
 dispatch_async(dispatch_get_main_queue(),^{
 if(!enabled() || ![pref(@"MonitorCPU",@YES) boolValue] || testPending || window)return;
 if(!lastAlert)lastAlert=[NSMutableDictionary dictionary];
 NSArray *ignored=PGIgnored();
 for(NSDictionary *row in eligible){
 NSString *name=row[@"name"];
 if([ignored containsObject:name])continue;
 NSNumber *last=lastAlert[name];if(last && PGNow()-last.doubleValue<cooldown)continue;
 if(PGShow(row)){lastAlert[name]=@(PGNow());break;}
 }
 });
 }
}
static void PGStartMonitor(void){
 if(pgTimer)return;
 dispatch_queue_t q=dispatch_queue_create("com.nextsolution.processguard.sampler",DISPATCH_QUEUE_SERIAL);
 pgTimer=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,q);
 dispatch_source_set_timer(pgTimer,dispatch_time(DISPATCH_TIME_NOW,0),5*NSEC_PER_SEC,NSEC_PER_SEC);
 dispatch_source_set_event_handler(pgTimer,^{PGSample();});
 dispatch_resume(pgTimer);
}
