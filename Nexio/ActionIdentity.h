#pragma once
#import <Foundation/Foundation.h>
#import <CommonCrypto/CommonDigest.h>
#import <mach-o/loader.h>
#import <stddef.h>
#import <stdint.h>
#import <string.h>

// Shared build/runtime verifier for the single arm64 Nexio Action binary.
// Normalize only RootHide's documented __TEXT branding words and the first
// code-page digest in each CodeDirectory. All other bytes remain pinned.
static inline NSString *NXHex(const unsigned char *b,size_t n){
    NSMutableString *s=[NSMutableString stringWithCapacity:n*2];
    for(size_t i=0;i<n;i++)[s appendFormat:@"%02x",b[i]];
    return s;
}
static inline uint32_t NXBE32(const uint8_t *p){
    return ((uint32_t)p[0]<<24)|((uint32_t)p[1]<<16)|((uint32_t)p[2]<<8)|p[3];
}
static inline BOOL NXBounds(NSUInteger size,NSUInteger offset,NSUInteger count){
    return offset<=size&&count<=size-offset;
}
static inline NSString *NXNormalizedIdentity(NSData *input,NSSet<NSString *> **directories){
    if(!input||input.length<sizeof(struct mach_header_64)||input.length>16*1024*1024)return nil;
    NSMutableData *copy=[input mutableCopy];
    uint8_t *p=copy.mutableBytes;
    NSUInteger size=copy.length;
    struct mach_header_64 h;memcpy(&h,p,sizeof(h));
    if(h.magic!=MH_MAGIC_64||h.cputype!=CPU_TYPE_ARM64||h.filetype!=MH_EXECUTE||!h.ncmds||h.ncmds>2048||!NXBounds(size,sizeof(h),h.sizeofcmds))return nil;
    NSUInteger end=sizeof(h)+h.sizeofcmds,off=sizeof(h),segmentBrand=0,sectionBrand=0,sig=0,sigSize=0;
    const char textPrefix[8]={'_','_','T','E','X','T',0,0};
    for(uint32_t i=0;i<h.ncmds;i++){
        struct load_command lc;
        if(!NXBounds(end,off,sizeof(lc)))return nil;
        memcpy(&lc,p+off,sizeof(lc));
        if(lc.cmdsize<sizeof(lc)||!NXBounds(end,off,lc.cmdsize))return nil;
        if(lc.cmd==LC_SEGMENT_64){
            struct segment_command_64 seg;
            if(lc.cmdsize<sizeof(seg))return nil;
            memcpy(&seg,p+off,sizeof(seg));
            if(!memcmp(seg.segname,textPrefix,8)){
                if(segmentBrand||!seg.nsects||lc.cmdsize<sizeof(seg)+sizeof(struct section_64))return nil;
                struct section_64 section;memcpy(&section,p+off+sizeof(seg),sizeof(section));
                if(memcmp(section.segname,textPrefix,8))return nil;
                segmentBrand=off+offsetof(struct segment_command_64,segname)+8;
                sectionBrand=off+sizeof(seg)+offsetof(struct section_64,segname)+8;
            }
        }else if(lc.cmd==LC_CODE_SIGNATURE){
            struct linkedit_data_command cmd;
            if(sig||lc.cmdsize<sizeof(cmd))return nil;
            memcpy(&cmd,p+off,sizeof(cmd));sig=cmd.dataoff;sigSize=cmd.datasize;
        }
        off+=lc.cmdsize;
    }
    if(off!=end||!segmentBrand||!sectionBrand||sig<end||sigSize<12||!NXBounds(size,sig,sigSize))return nil;
    const uint8_t *s=p+sig;
    if(NXBE32(s)!=0xfade0cc0)return nil;
    NSUInteger total=NXBE32(s+4),count=NXBE32(s+8);
    if(total<12||total>sigSize||!count||count>128||!NXBounds(total,12,count*8))return nil;
    NSMutableSet<NSString *> *hashes=[NSMutableSet set];
    NSMutableArray<NSValue *> *slots=[NSMutableArray array];
    for(NSUInteger i=0;i<count;i++){
        NSUInteger type=NXBE32(s+12+i*8),at=NXBE32(s+16+i*8);
        if(type!=0&&(type<0x1000||type>0x1005))continue;
        if(at<12+count*8||!NXBounds(total,at,44))return nil;
        const uint8_t *cd=s+at;
        if(NXBE32(cd)!=0xfade0c02)return nil;
        NSUInteger len=NXBE32(cd+4),hashOff=NXBE32(cd+16),ncode=NXBE32(cd+28),codeLimit=NXBE32(cd+32);
        NSUInteger hashSize=cd[36],hashType=cd[37],pageShift=cd[39];
        if(len<44||!NXBounds(total,at,len)||!ncode||!hashSize||hashOff<44||!NXBounds(len,hashOff,hashSize)||ncode>(len-hashOff)/hashSize||!codeLimit||codeLimit>sig||pageShift<12||pageShift>16)return nil;
        unsigned char digest[CC_SHA384_DIGEST_LENGTH]={0};
        if(hashType==1&&hashSize==20)CC_SHA1(cd,(CC_LONG)len,digest);
        else if((hashType==2&&hashSize==32)||(hashType==3&&hashSize==20))CC_SHA256(cd,(CC_LONG)len,digest);
        else if(hashType==4&&hashSize==48)CC_SHA384(cd,(CC_LONG)len,digest);
        else return nil;
        NSString *cdhash=NXHex(digest,20);
        unsigned char pageDigest[CC_SHA384_DIGEST_LENGTH]={0};
        CC_LONG pageBytes=(CC_LONG)MIN(codeLimit,((NSUInteger)1<<pageShift));
        if(hashType==1)CC_SHA1(p,pageBytes,pageDigest);
        else if(hashType==2||hashType==3)CC_SHA256(p,pageBytes,pageDigest);
        else CC_SHA384(p,pageBytes,pageDigest);
        // Never accept a directory whose first code page hash is invalid.
        // RootHide may leave unused alternate directories unchanged.
        if(!memcmp(pageDigest,cd+hashOff,hashSize))[hashes addObject:cdhash];
        [slots addObject:[NSValue valueWithRange:NSMakeRange(sig+at+hashOff,hashSize)]];
    }
    if(!hashes.count)return nil;
    memset(p+segmentBrand,0,8);memset(p+sectionBrand,0,8);
    for(NSValue *v in slots){NSRange range=v.rangeValue;memset(p+range.location,0,range.length);}
    unsigned char normalized[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(p,(CC_LONG)size,normalized);
    if(directories)*directories=[hashes copy];
    return NXHex(normalized,sizeof(normalized));
}
