#include "../Policy.h"
#include <assert.h>
#include <stdio.h>

static void gates(void) {
    const char *domain="NanoRegistry",*key="networkrelay_pairing";
    NWWindow w={1000,100000,NWCameraRequest,0};
#define DECIDE(value) NWChoose(domain,key,value,true,true,true,true,w,1100,100100)
    assert(DECIDE(false)==NWSelect && DECIDE(true)==NWNative);
    assert(NWChoose(domain,key,false,true,true,true,false,w,1100,100100)==NWNoEngine);
    assert(NWChoose(domain,key,false,false,true,true,true,w,1100,100100)==NWDisabled);
    assert(NWChoose(domain,key,false,true,false,true,true,w,1100,100100)==NWDisabled);
    assert(NWChoose(domain,key,false,true,true,false,true,w,1100,100100)==NWDisabled);
    assert(NWChoose(domain,key,false,true,true,true,true,w,999,99999)==NWOutside);
    assert(NWChoose(domain,key,false,true,true,true,true,w,1100,102000)==NWOutside);
    assert(NWChoose(domain,key,false,true,true,true,true,w,91001,190001)==NWOutside);
    w.closed=1; assert(DECIDE(false)==NWOutside); w.closed=0;
    w.kind=NWManual; assert(DECIDE(false)==NWOutside);
    w.kind=42; assert(DECIDE(false)==NWOutside);
    w.kind=NWPreview; assert(DECIDE(false)==NWSelect);
    assert(NWChoose(domain,key,false,true,true,true,true,w,121001,220001)==NWOutside);
    key="networkrelay_pairing_extra"; assert(DECIDE(false)==NWOther);
    key="networkrelay_pairing"; domain="Bridge"; assert(DECIDE(false)==NWOther);
    domain=NULL; assert(DECIDE(false)==NWOther);
    key=NULL; domain="NanoRegistry"; assert(DECIDE(false)==NWOther);
#undef DECIDE
    puts("PASS exact feature, process support, manual exclusion, user switches, clocks and expiry");
}

static void timeoutReplay(const char *path) {
    // Both alternatives are tested. The previous release emitted one shared
    // transaction label so it is impossible to recover the route from that log.
    NWEvidence e={0};
    NWStatus s[NWStageCount];
    const uint64_t tag=200;
    NWConsume(&e,0,1,"BRIDGE_LIVE");
    NWConsume(&e,0,2,"SELFTEST_OK");
    NWStages(&e,s); assert(s[NWFeature]==NWNotObserved);
    NWConsume(&e,0,3,"FEATURE_QUERY");
    NWConsume(&e,100,100,"CAMERA_VISIBLE");
    NWConsume(&e,100,120,"PAIRED_OR_OFF_ALERT");
    NWConsume(&e,tag,200,"CAMERA_REQUEST");
    NWConsume(&e,tag,202,"REQUEST_RETURNED");
    NWConsume(&e,tag,274,"SCANNED_DEVICE_NIL");
    NWConsume(&e,tag,294,path);
    NWConsume(&e,tag,358,"BT_POWERED");
    NWConsume(&e,tag,359,"SCAN_ACTIVE");
    NWConsume(&e,tag,10455,"EP_WARNING");
    NWConsume(&e,tag,60199,"EP_TRANSACTION_ENDED");
    NWConsume(&e,tag,60200,"SCAN_STOPPED");
    NWStages(&e,s);
    assert(e.direct!=e.relay && e.direct==(!strcmp(path,"EP_DIRECT_BEGIN")));
    assert(e.endedAt-e.startAt==59999 && e.warningAt-e.scanAt==10096);
    for (int n=0;n<=NWScan;n++) assert(s[n]==NWPass);
    assert(s[NWRequest]==NWPass && s[NWCallback]==NWNotObserved && s[NWCandidate]==NWNotObserved);
    assert(e.completed && e.warning && e.stopped && !e.epSuccess);
    for (int n=NWHandshake;n<NWStageCount;n++) assert(s[n]==NWNotReached);
    printf("PASS %s with 10.096 s warning and 59.999 s transaction end, no pairing inferred\n",path);
}

static void evidence(void) {
    NWEvidence e={0}; NWStatus s[NWStageCount];
    assert(NWStageCount==13);
#define EVENT(event) NWConsume(&e,1000,1200,#event)
#define EXPECT(stage,status) do { NWStages(&e,s); assert(s[stage]==(status)); } while (0)
    EXPECT(NWInjection,NWNotObserved);
    EVENT(BRIDGE_LIVE); EVENT(SELFTEST_OK); EVENT(SCAN_OBSERVER);
    EXPECT(NWFeature,NWNotObserved); EXPECT(NWScan,NWNotReached);
    EVENT(FEATURE_QUERY); EVENT(CAMERA_VISIBLE); EVENT(PREVIEW_RELAY_SELECTED); EVENT(CAMERA_REQUEST);
    assert(e.selected && !e.relay && !e.transaction);
    EXPECT(NWRequest,NWNotObserved); EXPECT(NWCamera,NWPass);
    EVENT(REQUEST_RETURNED); EVENT(BT_POWERED); EVENT(SCAN_ACTIVE);
    EXPECT(NWRequest,NWNotObserved);
    EVENT(EP_DIRECT_BEGIN); assert(e.direct && !e.relay && e.selected);
    EXPECT(NWRequest,NWPass); EXPECT(NWScan,NWPass); EXPECT(NWCandidate,NWNotObserved);
    EVENT(CB_PACKET); assert(e.raw && !e.central && !e.callback);
    EVENT(CENTRAL_RESULT); EVENT(DAEMON_RESULT); assert(e.central && e.routeOther);
    EXPECT(NWCallback,NWNotObserved); EXPECT(NWCandidate,NWNotObserved); EXPECT(NWCompletion,NWNotReached);
    EVENT(EP_RESULT); EXPECT(NWCallback,NWPass); EXPECT(NWCandidate,NWNotObserved);
    EVENT(NATIVE_WATCH_MATCH); EXPECT(NWCandidate,NWPass); EXPECT(NWCompletion,NWNotObserved);
    EVENT(EP_OUTCOME_AVAILABLE); EXPECT(NWHandshake,NWNotObserved);
    EVENT(EP_SUCCESS); EXPECT(NWHandshake,NWNotObserved); EXPECT(NWRegistration,NWNotObserved);
    EVENT(MATCH_PAIRED); EXPECT(NWHandshake,NWPass); EVENT(MATCH_ACTIVE);
    EXPECT(NWRegistration,NWPass); EXPECT(NWCompletion,NWNotObserved);
    EVENT(MATCH_SETUP_COMPLETE); EXPECT(NWCompletion,NWNotObserved);
    EVENT(EP_TRANSACTION_ENDED); EXPECT(NWCompletion,NWPass); EXPECT(NWPersistent,NWUnavailable);
    EVENT(MATCH_ONLINE); NWConsume(&e,1000,61199,"MATCH_ONLINE"); EXPECT(NWPersistent,NWNotObserved);
    NWConsume(&e,1000,61200,"MATCH_ONLINE"); EXPECT(NWPersistent,NWPass);
    EVENT(MATCH_OFFLINE); EXPECT(NWPersistent,NWFailed);
    EVENT(EP_FAILURE); EXPECT(NWCompletion,NWFailed);
    NWConsume(&e,80000,80000,"CAMERA_REQUEST"); EVENT(EP_SUCCESS);
    NWConsume(&e,80000,80001,"COMPANION_TOO_OLD");
    EXPECT(NWCompatibility,NWFailed); EXPECT(NWPersistent,NWNotReached);
    assert(!e.epSuccess && !e.callback && !e.scanning && !e.selected && !e.direct && !e.raw && e.feature && e.camera);
    EVENT(BRIDGE_LIVE); EXPECT(NWFeature,NWNotObserved); EXPECT(NWRequest,NWNotReached);
    EVENT(UNSUPPORTED); EXPECT(NWInjection,NWUnavailable);
#undef EVENT
#undef EXPECT
    puts("PASS 13 stages, selected vs actual transport, distinct callback layers and persistence");
}
static void startup(void) {
    const char *domain="NanoRegistry",*key="networkrelay_pairing";
    unsigned mask=0;
    assert(!NWTransactionMethod("pairingCompleted","v20@0:8B16",&mask));
    assert(!NWTransactionMethod("missing","v16@0:8",&mask));
    assert(NWTransactionMethod("_beginDirectBluetoothPairingTransaction","v16@0:8",&mask));
    assert(NWTransactionMethod("pairingCompleted","v16@0:8",&mask));
    assert(!NWTransactionMethod("_beginNetworkRelayBluetoothPairingTransaction","@16@0:8",&mask));
    assert(NWFirstRelay(domain,key,false,true,true,true,true,mask==7,false,false,(NWWindow){0},1000,1344)==NWBootNoABI);
    assert(NWTransactionMethod("_beginNetworkRelayBluetoothPairingTransaction","v16@0:8",&mask) && mask==7);
    assert(NWFirstRelay(domain,key,false,true,true,true,true,mask==7,false,false,(NWWindow){0},1000,1344)==NWBootSelected);
    assert(NWFirstRelay(domain,key,true,true,true,true,true,true,false,false,(NWWindow){0},1000,1344)==NWBootNativeOn);
    assert(NWFirstRelay(domain,key,false,true,true,true,false,true,false,false,(NWWindow){0},1000,1344)==NWBootDisabled);
    assert(NWFirstRelay(domain,key,false,true,true,true,true,true,true,false,(NWWindow){0},1000,1344)==NWBootHeld);
    assert(NWFirstRelay(domain,key,false,true,true,false,true,true,false,false,(NWWindow){0},1000,1344)==NWBootSkip);
    assert(NWFirstRelay(domain,key,false,true,false,true,true,true,false,false,(NWWindow){0},1000,1344)==NWBootSkip);
    assert(NWFirstRelay(domain,key,false,false,true,true,true,true,false,false,(NWWindow){0},1000,1344)==NWBootSkip);
    assert(NWFirstRelay(domain,"other",false,true,true,true,true,true,false,false,(NWWindow){0},1000,1344)==NWBootSkip);
    assert(NWFirstRelay("Bridge",key,false,true,true,true,true,true,false,false,(NWWindow){0},1000,1344)==NWBootSkip);
#define INITIAL(spent,window,now) NWFirstRelay(domain,key,false,true,true,true,true,true,false,spent,window,1000,now)
    NWWindow none={0}, w={2000,100000,NWManual,0};
    assert(INITIAL(false,none,999)==NWBootSkip);
    assert(INITIAL(false,none,6001)==NWBootSelected);
    assert(INITIAL(false,none,34934)==NWBootSelected);
    assert(INITIAL(false,none,3601000)==NWBootSelected);
    assert(INITIAL(true,none,34934)==NWBootSkip);
    assert(INITIAL(false,w,34934)==NWBootSkip);
    w.kind=NWPreview; assert(INITIAL(false,w,34934)==NWBootSkip);
    w.kind=NWCameraRequest; assert(INITIAL(false,w,34934)==NWBootSkip);
    w.closed=1; assert(INITIAL(false,w,34934)==NWBootSkip);
    w.tick=999; assert(INITIAL(false,w,34934)==NWBootSelected);
    w.closed=0; assert(INITIAL(false,w,34934)==NWBootSkip);
    assert(!NWBeforeAttempt(false,none,0,34934));
#undef INITIAL
    puts("PASS first daemon query regardless of delay, one use, session boundaries, signatures, switches and recovery");
}

static void startupReplay(void) {
    // Timing relative to daemon launch. Neither the original flag value nor the
    // effect of a changed response was recorded by 1.1.6. Exercise both paths.
    for (int route=0;route<2;route++) {
        NWEvidence e={0};
        NWStatus s[NWStageCount];
        const uint64_t t=1000,tag=t+148110;
        NWConsume(&e,0,t,"DAEMON_LIVE");
        NWConsume(&e,0,t+2,"BOOT_ABI_VERIFIED");
        NWBootChoice initial=NWFirstRelay("NanoRegistry","networkrelay_pairing",false,true,
            true,true,true,true,false,false,(NWWindow){0},t,t+344);
        assert(initial==NWBootSelected);
        NWConsume(&e,0,t+344,"FIRST_RELAY_OFF_TO_ON");
        NWConsume(&e,0,t+729,"EP_ROUTES_VERIFIED");
        NWConsume(&e,0,t+116168,"BRIDGE_LIVE");
        NWConsume(&e,0,t+118400,"FEATURE_QUERY");
        NWConsume(&e,t+119275,t+119276,"CAMERA_VISIBLE");
        NWConsume(&e,t+119275,t+128933,"EP_WARNING");
        NWConsume(&e,tag,tag+1,"CAMERA_REQUEST");
        NWConsume(&e,tag,tag+2,"REQUEST_RETURNED");
        assert(e.boot.first==NWBootSelected && !e.relay && !e.direct && !e.warning);
        NWConsume(&e,tag,tag+85,route?"EP_RELAY_BEGIN":"EP_DIRECT_BEGIN");
        NWConsume(&e,tag,tag+109,"BT_POWERED");
        NWConsume(&e,tag,tag+110,"SCAN_ACTIVE");
        NWConsume(&e,tag,tag+10207,"EP_WARNING");
        NWConsume(&e,tag,tag+60003,"EP_TRANSACTION_ENDED");
        NWConsume(&e,tag,tag+60004,"SCAN_STOPPED");
        NWConsume(&e,tag,tag+60092,"RELAY_CLOSED_OFF");
        NWStages(&e,s);
        assert(e.boot.firstQuery-e.boot.started==344 && e.boot.first==NWBootSelected && !e.boot.bridgeAtQuery);
        assert(e.lateQuery && !e.lateNative && e.lateAt-e.endedAt==89 && !e.query);
        assert(e.relay==(bool)route && e.direct!=e.relay);
        assert(e.warningAt-e.scanAt==10097 && e.endedAt-e.startAt==60002);
        assert(s[NWRequest]==NWPass && s[NWCompletion]!=NWPass && s[NWHandshake]!=NWPass);
        NWConsume(&e,0,t+240000,"DAEMON_LIVE");
        NWConsume(&e,0,t+240001,"BOOT_SAFETY_HOLD");
        NWConsume(&e,0,t+240344,"FIRST_RELAY_OFF_HELD");
        NWConsume(&e,0,t+240500,"BRIDGE_LIVE");
        assert(e.boot.recovery && e.boot.first==NWBootHeld && !e.attempt && !e.lateQuery);
    }
    puts("PASS 1.1.6 timing under direct and relay alternatives, post-close query isolated, no false pairing");
}

static void delayedReplay(void) {
    // 1.1.7 recorded a native OFF 132 ms after Bridge, before route observers
    // were ready. Model the new response and retain the observed direct path.
    const uint64_t t=1000,tag=t+120914;
    NWEvidence e={0};
    NWStatus s[NWStageCount];
    NWConsume(&e,0,t,"DAEMON_LIVE");
    NWConsume(&e,0,t+1,"BOOT_ABI_VERIFIED");
    NWConsume(&e,0,t+33802,"BRIDGE_LIVE");
    NWBootChoice answer=NWFirstRelay("NanoRegistry","networkrelay_pairing",false,true,
        true,true,true,e.boot.verified!=0,false,false,(NWWindow){0},t,t+33934);
    assert(answer==NWBootSelected);
    NWConsume(&e,0,t+33934,"FIRST_RELAY_OFF_TO_ON");
    NWConsume(&e,0,t+33942,"EP_ROUTES_VERIFIED");
    assert(e.boot.firstQuery-e.boot.started==33934 && e.boot.firstQuery-e.boot.bridgeAtQuery==132);
    assert(!e.direct && !e.relay && !e.transaction);
    NWConsume(&e,0,t+45024,"FEATURE_QUERY");
    NWConsume(&e,t+45891,t+45893,"CAMERA_VISIBLE");
    NWConsume(&e,t+45891,t+55456,"EP_WARNING");
    NWConsume(&e,t+83607,t+83612,"CAMERA_VISIBLE");
    NWConsume(&e,t+83607,t+93092,"EP_WARNING");
    NWConsume(&e,tag,tag+9,"CAMERA_REQUEST");
    NWConsume(&e,tag,tag+12,"REQUEST_RETURNED");
    NWConsume(&e,tag,tag+76,"SCANNED_DEVICE_NIL");
    NWConsume(&e,tag,tag+92,"EP_DIRECT_BEGIN");
    NWConsume(&e,tag,tag+128,"BT_POWERED");
    NWConsume(&e,tag,tag+128,"EP_OUTCOME_AVAILABLE");
    NWConsume(&e,tag,tag+128,"SCAN_ACTIVE");
    NWConsume(&e,tag,tag+10230,"EP_WARNING");
    NWConsume(&e,tag,tag+60005,"EP_TRANSACTION_ENDED");
    NWConsume(&e,tag,tag+60006,"SCAN_STOPPED");
    NWWindow closed={tag,1000000,NWCameraRequest,1};
    assert(!NWBeforeAttempt(false,closed,t,tag+60088));
    assert(NWChoose("NanoRegistry","networkrelay_pairing",false,true,true,true,true,
                    closed,tag+60088,1060088)==NWOutside);
    NWConsume(&e,tag,tag+60088,"RELAY_CLOSED_OFF");
    assert(e.boot.first==NWBootSelected && e.direct && !e.relay && !e.query);
    assert(e.warningAt-e.scanAt==10102 && e.endedAt-e.startAt==59996);
    assert(e.lateQuery && !e.lateNative && e.lateAt-e.endedAt==83);
    NWStages(&e,s);
    for (int n=0;n<=NWScan;n++) assert(s[n]==NWPass);
    assert(s[NWRequest]==NWPass && s[NWCandidate]==NWNotObserved && s[NWCallback]==NWNotObserved);
    for (int n=NWHandshake;n<NWStageCount;n++) assert(s[n]==NWNotReached);
    NWConsume(&e,0,tag+80000,"BRIDGE_LIVE");
    assert(e.boot.firstQuery-e.boot.bridgeAtQuery==132 && !e.attempt);
    puts("PASS 1.1.7 replay at 33.934 s, +132 ms from Bridge, 10.102 s warning, 59.996 s end, +83 ms unchanged");
}

int main(void) {
    startup(); startupReplay(); delayedReplay();
    gates(); timeoutReplay("EP_DIRECT_BEGIN"); timeoutReplay("EP_RELAY_BEGIN"); evidence();
    return 0;
}
