#ifndef NEXTWATCH_POLICY_H
#define NEXTWATCH_POLICY_H
#include <stdbool.h>
#include <stdint.h>
#include <string.h>

// Monotonic and wall clocks must both agree. No device identifier is stored.
typedef struct {
    uint64_t tick, wall;
    uint32_t kind, closed;
} NWWindow;
enum { NWManual = 0, NWCameraRequest = 1, NWPreview = 2 };
enum { NWRecoveryMS = 15000, NWPreviewMS = 120000, NWRequestMS = 90000, NWObserveMS = 900000 };
static inline bool NWFresh(NWWindow w, uint64_t now, uint64_t wall, uint64_t max) {
    if (!w.tick || !w.wall || now < w.tick || wall < w.wall) return false;
    uint64_t a = now - w.tick, b = wall - w.wall;
    return a <= max && b <= max && a <= b + 250 && b <= a + 250;
}

// This selects an existing pairing transport only if the OS actually queries it.
// An Apple feature result, a pairing transaction and a pairing outcome are distinct.
typedef enum { NWOther, NWDisabled, NWOutside, NWNoEngine, NWNative, NWSelect } NWChoice;
static inline bool NWRelayKey(const char *domain,const char *key) {
    return domain && key && !strcmp(domain,"NanoRegistry") && !strcmp(key,"networkrelay_pairing");
}
static inline NWChoice NWChoose(const char *domain,const char *key,bool native,
        bool supported,bool master,bool experiment,bool engine,NWWindow w,uint64_t now,uint64_t wall) {
    if (!NWRelayKey(domain,key)) return NWOther;
    if (!supported || !master || !experiment) return NWDisabled;
    if (w.closed || (w.kind!=NWCameraRequest && w.kind!=NWPreview) ||
        !NWFresh(w,now,wall,w.kind==NWCameraRequest?NWRequestMS:NWPreviewMS)) return NWOutside;
    if (native) return NWNative;
    return engine ? NWSelect : NWNoEngine;
}

// The first read can precede Bridge or follow its launch by a few milliseconds.
// An existing attempt uses the separate, time-limited camera policy above.
// A closed window from a previous daemon is not an active attempt.
static inline bool NWBeforeAttempt(bool consumed,NWWindow w,uint64_t started,uint64_t now) {
    if (consumed || !started || now<started) return false;
    return !w.tick || (w.closed && w.tick<started);
}
typedef enum {
    NWBootSkip, NWBootNativeOn, NWBootDisabled, NWBootNoABI, NWBootHeld, NWBootSelected
} NWBootChoice;
static inline NWBootChoice NWFirstRelay(const char *domain,const char *key,bool native,
        bool daemon,bool supported,bool master,bool experiment,bool abi,bool held,
        bool consumed,NWWindow w,uint64_t started,uint64_t now) {
    if (!daemon || !supported || !master || !NWRelayKey(domain,key) ||
        !NWBeforeAttempt(consumed,w,started,now)) return NWBootSkip;
    if (native) return NWBootNativeOn;
    if (!experiment) return NWBootDisabled;
    if (held) return NWBootHeld;
    if (!abi) return NWBootNoABI;
    return NWBootSelected;
}
static inline bool NWTransactionMethod(const char *name,const char *encoding,unsigned *mask) {
    if (!name || !encoding || !mask || strcmp(encoding,"v16@0:8")) return false;
    if (!strcmp(name,"_beginDirectBluetoothPairingTransaction")) *mask|=1u;
    else if (!strcmp(name,"_beginNetworkRelayBluetoothPairingTransaction")) *mask|=2u;
    else if (!strcmp(name,"pairingCompleted")) *mask|=4u;
    else return false;
    return true;
}
typedef struct {
    uint64_t started,firstQuery,verified,bridgeAt,bridgeAtQuery;
    NWBootChoice first;
    bool recovery;
} NWBootReport;

typedef enum { NWPass, NWFailed, NWNotReached, NWNotObserved, NWUnavailable } NWStatus;
enum {
    NWInjection, NWFeature, NWCamera, NWBluetooth, NWScan, NWCandidate, NWCallback,
    NWRequest, NWHandshake, NWCompatibility, NWRegistration, NWCompletion, NWPersistent,
    NWStageCount
};
static inline const char *NWStatusName(NWStatus s) {
    static const char *const names[]={"PASS","FAILED","NOT REACHED","NOT OBSERVED","UNAVAILABLE"};
    return names[s];
}

// All inputs are fixed event codes. Never infer identity from an advertisement,
// a temporary registry entry, a method installation or a successful self-test.
typedef struct {
    NWBootReport boot;
    uint64_t attempt;
    bool lateQuery,lateNative;
    uint64_t lateAt;
    bool live, unsupported, feature, featureFailed, featureMissing, camera;
    bool powered, powerFailure, scanning, scanFailed, callback, callbackMissing;
    bool request, forwarded, transaction, candidate, epSuccess, epFailure, incompatible;
    bool paired, active, setup, completed, transportAvailable, linked, disconnected;
    bool connectionGetter, warning, stopped;
    bool direct, relay, raw, central, query, selected, nativeRelay, unavailable;
    bool previewSelected, previewNative, previewUnavailable, previewQuery;
    bool routeOther, differentFilter, earlyQuery;
    uint64_t startAt, scanAt, warningAt, endedAt;
    uint64_t connectedAt;
} NWEvidence;
static inline void NWConsume(NWEvidence *e, uint64_t id, uint64_t ms, const char *code) {
#define IS(x) (strcmp(code, #x)==0)
    if (IS(DAEMON_LIVE)) {
        e->boot=(NWBootReport){.started=ms};
        return;
    }
    if (IS(BOOT_ABI_VERIFIED)) { e->boot.verified=ms; return; }
    if (IS(BOOT_SAFETY_HOLD)) { e->boot.recovery=true; return; }
    NWBootChoice choice=NWBootSkip;
    if (IS(FIRST_RELAY_OFF_TO_ON)) choice=NWBootSelected;
    if (IS(FIRST_RELAY_ALREADY_ON)) choice=NWBootNativeOn;
    if (IS(FIRST_RELAY_OFF_ABI_MISSING)) choice=NWBootNoABI;
    if (IS(FIRST_RELAY_OFF_HELD)) choice=NWBootHeld;
    if (IS(FIRST_RELAY_OFF_DISABLED)) choice=NWBootDisabled;
    if (choice!=NWBootSkip) {
        if (!e->boot.firstQuery) {
            e->boot.firstQuery=ms;
            e->boot.bridgeAtQuery=e->boot.bridgeAt;
            e->boot.first=choice;
        }
        return;
    }
    if (IS(BRIDGE_LIVE)) {
        NWBootReport boot=e->boot;
        boot.bridgeAt=ms;
        *e=(NWEvidence){.live=true,.boot=boot};
        return;
    }
    if (IS(UNSUPPORTED)) { *e=(NWEvidence){.unsupported=true}; return; }
    if (IS(FEATURE_QUERY)) { e->feature=true; e->live=true; }
    if (IS(RELAY_IDLE_ON) || IS(RELAY_IDLE_OFF)) e->earlyQuery=true;
    if (IS(CAMERA_VISIBLE)) {
        e->live=true; e->camera=true;
        e->previewQuery=e->previewSelected=e->previewNative=e->previewUnavailable=false;
    }
    if (IS(PREVIEW_RELAY_SELECTED)) { e->previewQuery=true; e->previewSelected=true; }
    if (IS(PREVIEW_RELAY_NATIVE)) { e->previewQuery=true; e->previewNative=true; }
    if (IS(PREVIEW_RELAY_UNAVAILABLE)) { e->previewQuery=true; e->previewUnavailable=true; }
    if (IS(FEATURE_FAILED)) e->featureFailed=true;
    if (IS(FEATURE_MISSING)) e->featureMissing=true;
    if (id && (IS(CAMERA_REQUEST) || IS(MANUAL_BEGIN) || IS(MANUAL_REQUEST))) {
        NWEvidence prev=*e;
        bool camera=IS(CAMERA_REQUEST);
        *e=(NWEvidence){.boot=prev.boot, .live=true, .feature=prev.feature, .camera=prev.camera,
           .earlyQuery=prev.earlyQuery, .startAt=ms, .selected=camera && prev.previewSelected,
           .nativeRelay=camera && prev.previewNative, .unavailable=camera && prev.previewUnavailable,
           .query=camera && prev.previewQuery,
           .featureFailed=prev.featureFailed, .featureMissing=prev.featureMissing,
           .attempt=id, .request=!IS(MANUAL_BEGIN)};
        return;
    }
    if (!id || id!=e->attempt) return;
    if (IS(RELAY_CLOSED_ON) || IS(RELAY_CLOSED_OFF)) {
        e->lateQuery=true; e->lateAt=ms; e->lateNative=IS(RELAY_CLOSED_ON);
        return;
    }
    if (IS(REQUEST_RETURNED)) e->forwarded=true;
    if (IS(RELAY_SELECTED)) { e->query=true; e->selected=true; }
    if (IS(RELAY_NATIVE)) { e->query=true; e->nativeRelay=true; }
    if (IS(RELAY_UNAVAILABLE)) { e->query=true; e->unavailable=true; }
    if (IS(RELAY_DISABLED)) e->query=true;
    if (IS(EP_DIRECT_BEGIN)) { e->transaction=true; e->direct=true; }
    if (IS(EP_RELAY_BEGIN)) { e->transaction=true; e->relay=true; }
    if (IS(CB_PACKET)) e->raw=true;
    if (IS(CENTRAL_RESULT)) e->central=true;
    if (IS(DAEMON_RESULT)) e->routeOther=true;
    if (IS(OTHER_SERVICE_FILTER)) e->differentFilter=true;
    if (IS(BT_POWERED)) e->powered=true;
    if (IS(BT_OFF_OR_DENIED)) e->powerFailure=true;
    if (IS(SCAN_ACTIVE)) { e->scanning=true; if (!e->scanAt) e->scanAt=ms; }
    if (IS(SCAN_REJECTED)) e->scanFailed=true;
    if (IS(SCAN_STOPPED)) e->stopped=true;
    if (IS(EP_WARNING)) { e->warning=true; if (!e->warningAt) e->warningAt=ms; }
    if (IS(EP_RESULT)) e->callback=true;
    if (IS(EP_HOOK_MISSING)) e->callbackMissing=true;
    if (IS(NATIVE_WATCH_MATCH)) e->candidate=true;
    if (IS(EP_OUTCOME_AVAILABLE)) e->transportAvailable=true;
    if (IS(EP_SUCCESS)) e->epSuccess=true;
    if (IS(EP_FAILURE)) e->epFailure=true;
    if (IS(COMPANION_TOO_OLD)) e->incompatible=true;
    if (IS(MATCH_PAIRED)) e->paired=true;
    if (IS(MATCH_ACTIVE)) e->active=true;
    if (IS(MATCH_SETUP_COMPLETE)) e->setup=true;
    if (IS(EP_TRANSACTION_ENDED)) { e->completed=true; e->endedAt=ms; }
    if (IS(CONNECTION_HOOK)) e->connectionGetter=true;
    if (IS(MATCH_ONLINE)) {
        e->connectionGetter=true;
        if (e->candidate && e->transaction && e->completed && e->epSuccess && e->paired && e->active && e->setup && !e->epFailure && !e->incompatible) {
            if (!e->connectedAt) e->connectedAt=ms;
            if (ms>=e->connectedAt && ms-e->connectedAt>=60000) e->linked=true;
            e->disconnected=false;
        }
    }
    if (IS(MATCH_OFFLINE)) {
        e->disconnected=e->connectedAt!=0 || e->disconnected;
        e->connectedAt=0;
        e->linked=false;
    }
#undef IS
}
static inline void NWStages(const NWEvidence *e, NWStatus s[NWStageCount]) {
    for (unsigned i=0;i<NWStageCount;i++) s[i]=e->unsupported?NWUnavailable:NWNotReached;
    if (e->unsupported) return;
    s[NWInjection]=e->live?NWPass:NWNotObserved;
    if (!e->live) return;
    s[NWFeature]=e->featureFailed?NWFailed:e->featureMissing?NWUnavailable:e->feature?NWPass:NWNotObserved;
    s[NWCamera]=e->camera?NWPass:NWNotObserved;
    if (!e->attempt) return;
    s[NWBluetooth]=e->powered?NWPass:e->powerFailure?NWFailed:NWNotObserved;
    s[NWScan]=e->scanFailed?NWFailed:e->scanning?NWPass:NWNotObserved;
    // A native relay need not traverse the direct Bluetooth delegate.
    const bool matched=e->candidate && (e->callback || (e->transaction && e->epSuccess && e->paired));
    if (e->scanning || e->callback || e->transaction) {
        s[NWCallback]=e->callback?NWPass:e->callbackMissing?NWUnavailable:NWNotObserved;
        s[NWCandidate]=matched?NWPass:NWNotObserved;
    }
    if (!e->request) return;
    // A returned Bridge request needs independent native activity on the daemon.
    s[NWRequest]=e->forwarded && e->transaction?NWPass:NWNotObserved;
    if (e->incompatible) s[NWCompatibility]=NWFailed;
    if (e->epFailure || e->incompatible) s[NWCompletion]=NWFailed;
    if (!matched) return;
    const bool accepted=e->forwarded && e->transaction && e->epSuccess && e->paired && !e->epFailure && !e->incompatible;
    const bool registered=accepted && e->active;
    const bool paired=registered && e->completed && e->setup;
    s[NWHandshake]=accepted?NWPass:e->transportAvailable?NWNotObserved:NWUnavailable;
    s[NWCompatibility]=e->incompatible?NWFailed:paired?NWPass:NWNotObserved;
    s[NWRegistration]=registered?NWPass:NWNotObserved;
    s[NWCompletion]=e->epFailure || e->incompatible?NWFailed:paired?NWPass:NWNotObserved;
    if (paired) s[NWPersistent]=e->disconnected?NWFailed:e->linked?NWPass:
                                 e->connectionGetter?NWNotObserved:NWUnavailable;
}
#endif
