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

// Facts about the NanoRegistry daemon itself. They are kept across a Bridge restart
// and reset when the daemon launches again.
typedef struct {
    uint64_t btAt,centralAt;
    bool btPowered,btOff,btPending,centralCreated,traceHold,traceArmed;
} NWDaemonReport;

// Tokens in the log never contain spaces, so every detail stays one word.
static inline void NWToken(const char *in,char *out,size_t cap) {
    size_t i=0;
    if (!out || !cap) return;
    for (;in && *in && i+1<cap;in++) {
        unsigned char c=(unsigned char)*in;
        bool ok=(c>='0'&&c<='9')||(c>='A'&&c<='Z')||(c>='a'&&c<='z')||
                c=='_'||c=='.'||c==':'||c=='-'||c=='@'||c=='^'||c=='{'||c=='}'||c=='='||c==',';
        out[i++]=ok?(char)c:'_';
    }
    out[i]=0;
}

// Method tracing is bounded. Only whole-register, integer-class signatures with at
// most six arguments are eligible, so one forwarding stub is ABI-transparent. Floats,
// structs by value and variadic-looking formatters are never wrapped.
static inline const char *NWSkipType(const char *p) {
    if (!p) return NULL;
    while (*p=='r'||*p=='n'||*p=='N'||*p=='o'||*p=='O'||*p=='R'||*p=='V') p++;
    switch (*p) {
        case 'v': case 'B': case 'c': case 'C': case 's': case 'S': case 'i': case 'I':
        case 'l': case 'L': case 'q': case 'Q': case ':': case '#': case '*':
            return p+1;
        case '@':
            p++;
            if (*p=='?') p++;
            return p;
        case '^': {
            p++;
            if (*p=='{' || *p=='(' || *p=='[') {
                const char open=*p, close=open=='{'?'}':open=='('?')':']';
                int depth=0;
                for (;*p;p++) {
                    if (*p==open) depth++;
                    else if (*p==close && --depth==0) return p+1;
                }
                return NULL;
            }
            if (*p=='^') return NWSkipType(p);
            return *p ? p+1 : NULL;
        }
        default: return NULL;
    }
}
static inline bool NWTraceSignature(const char *encoding,unsigned *args) {
    if (!encoding || !*encoding || !args) return false;
    const char *p=NWSkipType(encoding);
    if (!p) return false;
    while (*p>='0' && *p<='9') p++;
    unsigned n=0;
    while (*p) {
        p=NWSkipType(p);
        if (!p) return false;
        while (*p>='0' && *p<='9') p++;
        if (++n>8) return false;
    }
    if (n<2) return false;
    *args=n-2;
    return *args<=6;
}
static inline bool NWTraceSelector(const char *name) {
    static const char *const denied[]={
        "dealloc","description","debugDescription","hash","isEqual:","retain","release",
        "autorelease","retainCount","copy","mutableCopy","copyWithZone:","mutableCopyWithZone:",
        "encodeWithCoder:","initWithCoder:","forwardInvocation:","methodSignatureForSelector:",
        "respondsToSelector:","conformsToProtocol:","valueForKey:","setValue:forKey:",
        "valueForUndefinedKey:","setValue:forUndefinedKey:","supportsSecureCoding",
        "observeValueForKeyPath:ofObject:change:context:","initialize","load",NULL};
    if (!name || !*name || name[0]=='.' || (name[0]=='_' && name[1]=='_')) return false;
    for (const char *const *d=denied;*d;d++) if (!strcmp(name,*d)) return false;
    // Formatters and loggers can be variadic. Their encoding cannot show it.
    if (strstr(name,"ormat") || strstr(name,"Format") || strstr(name,"rintf")) return false;
    return true;
}
static inline bool NWTraceClass(const char *name) {
    if (!name || strncmp(name,"EP",2)) return false;
    static const char *const words[]={"Discover","Central","Scan","Advertis","Bluetooth",
                                      "Transport","Relay","Transaction",NULL};
    for (const char *const *w=words;*w;w++) if (strstr(name,*w)) return true;
    return false;
}

// 1.2.0 scan filter test. Only the EP central's own camera-pairing scan that asks for
// exactly the Watch pairing service is widened, and only while that request is open.
// Results are filtered in-process by the same service UUID before EP sees them.
typedef enum {
    NWRelaxApply, NWRelaxOff, NWRelaxHeld, NWRelaxWindow, NWRelaxFilter, NWRelaxOwner
} NWRelaxChoice;
static inline NWRelaxChoice NWRelaxScan(bool daemon,bool on,bool held,NWWindow w,uint64_t now,
                                        uint64_t wall,bool exactFilter,bool ownerReady) {
    if (!daemon || !on) return NWRelaxOff;
    if (held) return NWRelaxHeld;
    if (w.closed || w.kind!=NWCameraRequest || !NWFresh(w,now,wall,NWRequestMS)) return NWRelaxWindow;
    if (!exactFilter) return NWRelaxFilter;
    if (!ownerReady) return NWRelaxOwner;
    return NWRelaxApply;
}
// 1.2.1: a 32-bit FNV-1a fingerprint of the pairing name read from the camera code.
// Only the fingerprint and byte length cross processes, never the name.
static inline uint32_t NWHash(const char *s) {
    uint32_t h=2166136261u;
    for (;s && *s;s++) { h^=(uint8_t)*s; h*=16777619u; }
    return h;
}
typedef struct { uint64_t tick; uint32_t hash, length; } NWPairingName;
// Advertisement fields that can carry a 128-bit service UUID.
enum { NWFieldServices=1u, NWFieldOverflow=2u, NWFieldSolicited=4u, NWFieldServiceData=8u };

// Whether the response change and the transaction that actually ran agree.
typedef enum {
    NWPathUnknown, NWPathNativeDirect, NWPathNativeRelay,
    NWPathOverrideRelay, NWPathOverrideIgnored, NWPathBoth
} NWPathVerdict;
static inline NWPathVerdict NWPathFor(bool direct,bool relay,NWBootChoice first) {
    const bool selected=first==NWBootSelected;
    if (direct && relay) return NWPathBoth;
    if (relay) return selected?NWPathOverrideRelay:NWPathNativeRelay;
    if (direct) return selected?NWPathOverrideIgnored:NWPathNativeDirect;
    return NWPathUnknown;
}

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
    // 1.1.9 discovery lifecycle. Times are monotonic milliseconds of the first event.
    NWDaemonReport daemon;
    bool connectTried,scanUnfiltered,traceSummary;
    uint64_t rawAt,centralAt,routeAt,callbackAt,candidateAt,connectAt;
    unsigned traceFirst;
    // 1.2.0 scan filter test.
    bool relaxed,rawAny,advMatch;
    uint64_t advMatchAt;
    // 1.2.1 Watch identification.
    bool nameReady,nameMissing,nameMatch,forwardedByName;
    uint64_t nameMatchAt;
    // 1.2.2 Watch candidate and connection probe.
    bool candidateAdv,candidateForwarded,gattStarted,gattConnected,gattDone;
    unsigned gattServices;
    uint64_t watchAdvAt,gattConnectedAt;
    // 1.2.3 EP device collection.
    bool epDeviceAppeared,epDeviceDisplayable;
    uint64_t epDeviceAt;
} NWEvidence;
static inline void NWConsume(NWEvidence *e, uint64_t id, uint64_t ms, const char *code) {
#define IS(x) (strcmp(code, #x)==0)
    if (IS(DAEMON_LIVE)) {
        e->boot=(NWBootReport){.started=ms};
        e->daemon=(NWDaemonReport){0};
        return;
    }
    // Daemon-level facts. The tag may be zero before a pairing request exists.
    if (IS(BT_STATE_POWERED) || IS(BT_STATE_OFF_OR_DENIED) || IS(BT_STATE_PENDING)) {
        e->daemon.btAt=ms;
        e->daemon.btPowered=IS(BT_STATE_POWERED);
        e->daemon.btOff=IS(BT_STATE_OFF_OR_DENIED);
        e->daemon.btPending=IS(BT_STATE_PENDING);
        return;
    }
    if (IS(CB_CENTRAL_CREATED)) {
        if (!e->daemon.centralAt) e->daemon.centralAt=ms;
        e->daemon.centralCreated=true;
        return;
    }
    if (IS(TRACE_SAFETY_HOLD)) { e->daemon.traceHold=true; return; }
    if (IS(TRACE_ARMED)) { e->daemon.traceArmed=true; return; }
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
        NWDaemonReport daemon=e->daemon;
        boot.bridgeAt=ms;
        *e=(NWEvidence){.live=true,.boot=boot,.daemon=daemon};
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
        *e=(NWEvidence){.boot=prev.boot, .daemon=prev.daemon, .live=true, .feature=prev.feature, .camera=prev.camera,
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
    if (IS(CB_PACKET)) { e->raw=true; if (!e->rawAt) e->rawAt=ms; }
    if (IS(CENTRAL_RESULT)) { e->central=true; if (!e->centralAt) e->centralAt=ms; }
    if (IS(DAEMON_RESULT)) { e->routeOther=true; if (!e->routeAt) e->routeAt=ms; }
    if (IS(SCAN_UNFILTERED)) e->scanUnfiltered=true;
    if (IS(SCAN_FILTER_RELAXED)) e->relaxed=true;
    if (IS(CB_PACKET_UNFILTERED)) e->rawAny=true;
    if (IS(WATCH_ADV_MATCH)) { e->advMatch=true; if (!e->advMatchAt) e->advMatchAt=ms; }
    if (IS(PAIRING_NAME_READY)) e->nameReady=true;
    if (IS(PAIRING_NAME_MISSING)) e->nameMissing=true;
    if (IS(NAME_MATCH)) { e->nameMatch=true; if (!e->nameMatchAt) e->nameMatchAt=ms; }
    if (IS(FORWARD_BY_NAME)) e->forwardedByName=true;
    if (IS(CANDIDATE_SELECTED)) { e->candidateAdv=true; if (!e->watchAdvAt) e->watchAdvAt=ms; }
    if (IS(FORWARD_CANDIDATE)) e->candidateForwarded=true;
    if (IS(GATT_PROBE_START)) e->gattStarted=true;
    if (IS(GATT_CONNECTED)) { e->gattConnected=true; if (!e->gattConnectedAt) e->gattConnectedAt=ms; }
    if (IS(GATT_SERVICE)) e->gattServices++;
    if (IS(GATT_DONE)) e->gattDone=true;
    if (IS(EP_DEVICE_APPEARED)) { e->epDeviceAppeared=true; if (!e->epDeviceAt) e->epDeviceAt=ms; }
    if (IS(EP_DEVICE_DISPLAYABLE)) e->epDeviceDisplayable=true;
    if (IS(CB_CONNECT)) { e->connectTried=true; if (!e->connectAt) e->connectAt=ms; }
    if (IS(TRACE_FIRST)) e->traceFirst++;
    if (IS(TRACE_SUMMARY)) e->traceSummary=true;
    if (IS(OTHER_SERVICE_FILTER)) e->differentFilter=true;
    if (IS(BT_POWERED)) e->powered=true;
    if (IS(BT_OFF_OR_DENIED)) e->powerFailure=true;
    if (IS(SCAN_ACTIVE)) { e->scanning=true; if (!e->scanAt) e->scanAt=ms; }
    if (IS(SCAN_REJECTED)) e->scanFailed=true;
    if (IS(SCAN_STOPPED)) e->stopped=true;
    if (IS(EP_WARNING)) { e->warning=true; if (!e->warningAt) e->warningAt=ms; }
    if (IS(EP_RESULT)) { e->callback=true; if (!e->callbackAt) e->callbackAt=ms; }
    if (IS(EP_HOOK_MISSING)) e->callbackMissing=true;
    if (IS(NATIVE_WATCH_MATCH)) { e->candidate=true; if (!e->candidateAt) e->candidateAt=ms; }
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
    // The native central manager's own state is real evidence even if no scan followed.
    s[NWBluetooth]=e->powerFailure?NWFailed:(e->powered||e->daemon.btPowered)?NWPass:
                   e->daemon.btOff?NWFailed:NWNotObserved;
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
