#include "../Policy.h"
#include <assert.h>
#include <stdio.h>

static void gates(void) {
    NWContext c={true,true,true,true,true,true,true,true,true,false,true,true};
    NWWindow w={1000,100000,1,0};
    assert(NWEligible(c,w,1114,100114));
    assert(NWEligible(c,w,1132,100132));
    assert(NWEligible(c,w,3500,102500));
    assert(!NWEligible(c,w,3501,102501));
    assert(!NWEligible(c,w,999,99999));
    assert(!NWEligible(c,w,1100,101000));
    assert(!NWEligible(c,(NWWindow){0},1100,100100));
#define CHECK_OFF(field) do { NWContext tmp=c; tmp.field=false; assert(!NWEligible(tmp,w,1100,100100)); } while (0)
    CHECK_OFF(daemon); CHECK_OFF(supportedBuild); CHECK_OFF(master); CHECK_OFF(experiment);
    CHECK_OFF(nativeOwner); CHECK_OFF(powered); CHECK_OFF(idle); CHECK_OFF(exactSingleService);
    CHECK_OFF(optionsValid); CHECK_OFF(hasStopHook); CHECK_OFF(canObserve);
#undef CHECK_OFF
    c.alreadySoliciting=true; assert(!NWEligible(c,w,1100,100100)); c.alreadySoliciting=false;
    w.cameraRequest=0; assert(!NWEligible(c,w,1100,100100)); w.cameraRequest=1;
    w.claimed=1; assert(!NWEligible(c,w,1100,100100));
    puts("PASS single scan, clock bounds, stale / repeated request and every safety guard");
}
static void evidence(void) {
    NWEvidence e={0};
    NWStatus s[NWStageCount];
    assert(NWStageCount==13);
#define EVENT(event) NWConsume(&e,1000,1200,#event)
#define EXPECT(stage,status) do { NWStages(&e,s); assert(s[stage]==(status)); } while (0)
    EXPECT(NWInjection,NWNotObserved);
    EVENT(BRIDGE_LIVE); EVENT(SELFTEST_OK); EVENT(SCAN_OBSERVER);
    EXPECT(NWFeature,NWNotObserved); EXPECT(NWScan,NWNotReached);
    EVENT(FEATURE_QUERY); EVENT(CAMERA_VISIBLE); EVENT(CAMERA_REQUEST);
    EXPECT(NWRequest,NWNotObserved); EXPECT(NWCamera,NWPass);
    EVENT(REQUEST_RETURNED); EVENT(BT_POWERED); EVENT(SOLICITATION_ADDED);
    EXPECT(NWScan,NWNotObserved); EXPECT(NWRequest,NWNotObserved);
    EVENT(SCAN_ACTIVE); EVENT(SCANNED_DEVICE_NIL); EVENT(EP_WARNING); EVENT(SCAN_STOPPED);
    EXPECT(NWRequest,NWPass); EXPECT(NWScan,NWPass); EXPECT(NWCandidate,NWNotObserved);
    EXPECT(NWCallback,NWNotObserved); EXPECT(NWHandshake,NWNotReached); EXPECT(NWCompletion,NWNotReached);
    EVENT(CENTRAL_RESULT); EVENT(SOLICITED_MATCH); EVENT(EP_TRANSACTION); EVENT(EP_COMPLETED);
    EXPECT(NWCallback,NWNotObserved); EXPECT(NWCandidate,NWNotObserved); EXPECT(NWCompletion,NWNotReached);
    EVENT(EP_RESULT); EXPECT(NWCallback,NWPass); EXPECT(NWCandidate,NWNotObserved);
    EVENT(NATIVE_WATCH_MATCH); EXPECT(NWCandidate,NWPass); EXPECT(NWCompletion,NWNotObserved);
    EVENT(EP_OUTCOME_AVAILABLE); EXPECT(NWHandshake,NWNotObserved);
    EVENT(EP_SUCCESS); EXPECT(NWHandshake,NWPass); EXPECT(NWRegistration,NWNotObserved);
    EVENT(MATCH_PAIRED); EVENT(MATCH_ACTIVE); EXPECT(NWRegistration,NWPass); EXPECT(NWCompletion,NWNotObserved);
    EVENT(MATCH_SETUP_COMPLETE); EXPECT(NWCompletion,NWPass); EXPECT(NWPersistent,NWUnavailable);
    EVENT(MATCH_ONLINE); NWConsume(&e,1000,61199,"MATCH_ONLINE"); EXPECT(NWPersistent,NWNotObserved);
    NWConsume(&e,1000,61200,"MATCH_ONLINE"); EXPECT(NWPersistent,NWPass);
    EVENT(MATCH_OFFLINE); EXPECT(NWPersistent,NWFailed);
    EVENT(EP_FAILURE); EXPECT(NWCompletion,NWFailed);
    NWConsume(&e,80000,80000,"CAMERA_REQUEST"); EVENT(EP_SUCCESS);
    NWConsume(&e,80000,80001,"COMPANION_TOO_OLD");
    EXPECT(NWCompatibility,NWFailed); EXPECT(NWPersistent,NWNotReached);
    assert(!e.epSuccess && !e.callback && !e.scanning && e.feature && e.camera);
    EVENT(BRIDGE_LIVE); EXPECT(NWFeature,NWNotObserved); EXPECT(NWRequest,NWNotReached);
    EVENT(UNSUPPORTED); EXPECT(NWInjection,NWUnavailable);
#undef EVENT
#undef EXPECT
    puts("PASS 13 stages, timeout replay, unconfirmed results, failures, session separation and persistence");
}
int main(void) { gates(); evidence(); return 0; }
