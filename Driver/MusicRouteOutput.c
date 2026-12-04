#include <CoreAudio/AudioHardware.h>
#include <Security/Security.h>
#include <stdatomic.h>
#include "NullAudio.c"

/* Keep the device discoverable by its UID while Core Audio hides it from the output picker. */
enum { kMusicRouteLease = 'mrls' };
static const UInt64 kVisibilityAction = UINT64_C(1) << 63;
static dispatch_queue_t visibilityQueue;
static dispatch_source_t visibilityTimer;
static atomic_bool visible;
static pid_t leaseOwner;
static UInt64 leaseTicks, deadline, nextAction, pendingAction;
static Boolean pendingVisible;
static Boolean timerArmed;

static Boolean LeaseProperty(AudioObjectID object, const AudioObjectPropertyAddress *address)
{
    return object == kObjectID_Device && address &&
        address->mScope == kAudioObjectPropertyScopeGlobal &&
        address->mElement == kAudioObjectPropertyElementMain &&
        (address->mSelector == kMusicRouteLease || address->mSelector == kAudioObjectPropertyCustomPropertyInfoList);
}

static Boolean IsMusicRoute(pid_t client)
{
    if (client <= 0) return false;
    static dispatch_once_t once;
    static SecRequirementRef requirement;
    dispatch_once(&once, ^{
        SecRequirementCreateWithString(
            CFSTR("anchor apple generic and identifier \"dev.asher0913.MusicRoute\" and certificate leaf[subject.OU] = \"" MUSICROUTE_SIGNING_TEAM "\""),
            kSecCSDefaultFlags, &requirement);
    });
    if (!requirement) return false;
    CFNumberRef pid = CFNumberCreate(NULL, kCFNumberIntType, &client);
    const void *keys[] = {kSecGuestAttributePid};
    const void *values[] = {pid};
    CFDictionaryRef attributes = CFDictionaryCreate(NULL, keys, values, 1,
        &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    SecCodeRef code = NULL;
    Boolean valid = SecCodeCopyGuestWithAttributes(NULL, attributes, kSecCSDefaultFlags, &code) == errSecSuccess &&
        SecCodeCheckValidity(code, kSecCSStrictValidate, requirement) == errSecSuccess;
    if (code) CFRelease(code);
    CFRelease(attributes);
    CFRelease(pid);
    return valid;
}

static Boolean LeaseIsCurrent(void)
{
    return leaseOwner && mach_continuous_time() < deadline;
}

static void ReconcileVisibility(void)
{
    pthread_mutex_lock(&gPlugIn_StateMutex);
    Boolean desired = LeaseIsCurrent();
    if (!desired) leaseOwner = 0;
    UInt64 action = 0;
    if (!pendingAction && desired != atomic_load(&visible)) {
        action = pendingAction = kVisibilityAction | ++nextAction;
        pendingVisible = desired;
    }
    Boolean needsTimer = desired || pendingAction || atomic_load(&visible);
    pthread_mutex_unlock(&gPlugIn_StateMutex);

    if (action && gPlugIn_Host->RequestDeviceConfigurationChange(gPlugIn_Host, kObjectID_Device, action, NULL) != noErr) {
        pthread_mutex_lock(&gPlugIn_StateMutex);
        if (pendingAction == action) pendingAction = 0;
        pthread_mutex_unlock(&gPlugIn_StateMutex);
    }
    if (timerArmed != needsTimer) {
        timerArmed = needsTimer;
        dispatch_source_set_timer(visibilityTimer,
            needsTimer ? dispatch_time(DISPATCH_TIME_NOW, 200 * NSEC_PER_MSEC) : DISPATCH_TIME_FOREVER,
            200 * NSEC_PER_MSEC, 10 * NSEC_PER_MSEC);
    }
}

static OSStatus Initialize(AudioServerPlugInDriverRef driver, AudioServerPlugInHostRef host)
{
    OSStatus status = NullAudio_Initialize(driver, host);
    if (status != noErr) return status;
    leaseTicks = (UInt64)(gDevice_HostTicksPerFrame * gDevice_SampleRate * 4);
    visibilityQueue = dispatch_queue_create("dev.asher0913.MusicRoute.visibility", DISPATCH_QUEUE_SERIAL);
    visibilityTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, visibilityQueue);
    dispatch_source_set_timer(visibilityTimer, DISPATCH_TIME_FOREVER, DISPATCH_TIME_FOREVER, 0);
    dispatch_source_set_event_handler(visibilityTimer, ^{ ReconcileVisibility(); });
    dispatch_resume(visibilityTimer);
    return noErr;
}

static OSStatus Perform(AudioServerPlugInDriverRef driver, AudioObjectID device, UInt64 action, void *info)
{
    if (!(action & kVisibilityAction))
        return NullAudio_PerformDeviceConfigurationChange(driver, device, action, info);
    if (driver != gAudioServerPlugInDriverRef || device != kObjectID_Device) return kAudioHardwareBadObjectError;
    pthread_mutex_lock(&gPlugIn_StateMutex);
    if (action == pendingAction) {
        if (pendingVisible == LeaseIsCurrent()) atomic_store(&visible, pendingVisible);
        pendingAction = 0;
    }
    pthread_mutex_unlock(&gPlugIn_StateMutex);
    dispatch_async(visibilityQueue, ^{ ReconcileVisibility(); });
    return noErr;
}

static OSStatus Abort(AudioServerPlugInDriverRef driver, AudioObjectID device, UInt64 action, void *info)
{
    if (!(action & kVisibilityAction))
        return NullAudio_AbortDeviceConfigurationChange(driver, device, action, info);
    if (driver != gAudioServerPlugInDriverRef || device != kObjectID_Device) return kAudioHardwareBadObjectError;
    pthread_mutex_lock(&gPlugIn_StateMutex);
    if (action == pendingAction) pendingAction = 0;
    pthread_mutex_unlock(&gPlugIn_StateMutex);
    return noErr;
}

static Boolean HasProperty(AudioServerPlugInDriverRef driver, AudioObjectID object, pid_t client,
                           const AudioObjectPropertyAddress *address)
{
    if (driver == gAudioServerPlugInDriverRef && LeaseProperty(object, address)) return true;
    return NullAudio_HasProperty(driver, object, client, address);
}

static OSStatus IsSettable(AudioServerPlugInDriverRef driver, AudioObjectID object, pid_t client,
                           const AudioObjectPropertyAddress *address, Boolean *settable)
{
    if (driver != gAudioServerPlugInDriverRef || !LeaseProperty(object, address))
        return NullAudio_IsPropertySettable(driver, object, client, address, settable);
    if (!settable) return kAudioHardwareIllegalOperationError;
    *settable = address->mSelector == kMusicRouteLease;
    return noErr;
}

static OSStatus GetSize(AudioServerPlugInDriverRef driver, AudioObjectID object, pid_t client,
                         const AudioObjectPropertyAddress *address, UInt32 qualifierSize, const void *qualifier, UInt32 *size)
{
    if (driver != gAudioServerPlugInDriverRef || !LeaseProperty(object, address))
        return NullAudio_GetPropertyDataSize(driver, object, client, address, qualifierSize, qualifier, size);
    if (!size) return kAudioHardwareIllegalOperationError;
    *size = address->mSelector == kMusicRouteLease ? sizeof(CFPropertyListRef) : sizeof(AudioServerPlugInCustomPropertyInfo);
    return noErr;
}

static OSStatus GetData(AudioServerPlugInDriverRef driver, AudioObjectID object, pid_t client,
                        const AudioObjectPropertyAddress *address, UInt32 qualifierSize, const void *qualifier,
                        UInt32 capacity, UInt32 *size, void *data)
{
    if (driver != gAudioServerPlugInDriverRef || object != kObjectID_Device || !address)
        return NullAudio_GetPropertyData(driver, object, client, address, qualifierSize, qualifier, capacity, size, data);
    if (!size || !data) return kAudioHardwareIllegalOperationError;

    if (LeaseProperty(object, address)) {
        if (address->mSelector == kMusicRouteLease) {
            if (capacity < sizeof(CFPropertyListRef)) return kAudioHardwareBadPropertySizeError;
            pthread_mutex_lock(&gPlugIn_StateMutex);
            Boolean owns = client == leaseOwner && LeaseIsCurrent();
            pthread_mutex_unlock(&gPlugIn_StateMutex);
            *(CFPropertyListRef *)data = CFRetain(owns ? kCFBooleanTrue : kCFBooleanFalse);
            *size = sizeof(CFPropertyListRef);
        } else {
            if (capacity < sizeof(AudioServerPlugInCustomPropertyInfo)) return kAudioHardwareBadPropertySizeError;
            *(AudioServerPlugInCustomPropertyInfo *)data = (AudioServerPlugInCustomPropertyInfo){
                kMusicRouteLease, kAudioServerPlugInCustomPropertyDataTypeCFPropertyList,
                kAudioServerPlugInCustomPropertyDataTypeNone};
            *size = sizeof(AudioServerPlugInCustomPropertyInfo);
        }
        return noErr;
    }
    switch (address->mSelector) {
        case kAudioDevicePropertyDeviceIsAlive:
        case kAudioDevicePropertyDeviceCanBeDefaultDevice:
        case kAudioDevicePropertyDeviceCanBeDefaultSystemDevice:
        case kAudioDevicePropertyIsHidden:
            if (capacity < sizeof(UInt32)) return kAudioHardwareBadPropertySizeError;
            if (address->mSelector == kAudioDevicePropertyIsHidden)
                *(UInt32 *)data = !atomic_load(&visible);
            else
                *(UInt32 *)data = atomic_load(&visible) && address->mScope != kAudioObjectPropertyScopeInput;
            *size = sizeof(UInt32);
            return noErr;
        default:
            return NullAudio_GetPropertyData(driver, object, client, address, qualifierSize, qualifier, capacity, size, data);
    }
}

static OSStatus SetData(AudioServerPlugInDriverRef driver, AudioObjectID object, pid_t client,
                         const AudioObjectPropertyAddress *address, UInt32 qualifierSize, const void *qualifier,
                         UInt32 size, const void *data)
{
    if (driver != gAudioServerPlugInDriverRef || !LeaseProperty(object, address) ||
        address->mSelector != kMusicRouteLease)
        return NullAudio_SetPropertyData(driver, object, client, address, qualifierSize, qualifier, size, data);
    if (!data || size != sizeof(CFPropertyListRef)) return kAudioHardwareBadPropertySizeError;
    CFPropertyListRef request = *(const CFPropertyListRef *)data;
    if (!request || CFGetTypeID(request) != CFBooleanGetTypeID()) return kAudioHardwareIllegalOperationError;
    if (!IsMusicRoute(client)) return kAudioDevicePermissionsError;

    Boolean claim = CFBooleanGetValue(request);
    pthread_mutex_lock(&gPlugIn_StateMutex);
    Boolean taken = LeaseIsCurrent() && leaseOwner != client;
    if (!taken) {
        leaseOwner = claim ? client : 0;
        deadline = claim ? mach_continuous_time() + leaseTicks : 0;
    }
    pthread_mutex_unlock(&gPlugIn_StateMutex);
    if (taken) return kAudioDevicePermissionsError;
    dispatch_async(visibilityQueue, ^{ ReconcileVisibility(); });
    return noErr;
}

static OSStatus StartIO(AudioServerPlugInDriverRef driver, AudioObjectID device, UInt32 clientID)
{
    if (!atomic_load(&visible)) return kAudioHardwareNotRunningError;
    return NullAudio_StartIO(driver, device, clientID);
}

void *MusicRouteOutput_Create(CFAllocatorRef allocator, CFUUIDRef type)
{
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gAudioServerPlugInDriverInterface.Initialize = Initialize;
        gAudioServerPlugInDriverInterface.PerformDeviceConfigurationChange = Perform;
        gAudioServerPlugInDriverInterface.AbortDeviceConfigurationChange = Abort;
        gAudioServerPlugInDriverInterface.HasProperty = HasProperty;
        gAudioServerPlugInDriverInterface.IsPropertySettable = IsSettable;
        gAudioServerPlugInDriverInterface.GetPropertyDataSize = GetSize;
        gAudioServerPlugInDriverInterface.GetPropertyData = GetData;
        gAudioServerPlugInDriverInterface.SetPropertyData = SetData;
        gAudioServerPlugInDriverInterface.StartIO = StartIO;
    });
    return NullAudio_Create(allocator, type);
}
