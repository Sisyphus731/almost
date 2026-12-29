#ifndef HIDEventSystem_h
#define HIDEventSystem_h

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/hid/IOHIDUsageTables.h>
#include <IOKit/hid/IOHIDManager.h>
#include <IOKit/hidsystem/IOHIDEventSystemClient.h>
#include <IOKit/hidsystem/IOHIDServiceClient.h>

__BEGIN_DECLS
CF_ASSUME_NONNULL_BEGIN
CF_IMPLICIT_BRIDGING_ENABLED

/// Opaque reference to a low-level IOHIDEvent (used by Apple Silicon temperature sensors).
typedef struct CF_BRIDGED_TYPE(id) __IOHIDEvent * IOHIDEventRef;

enum {
    kIOHIDEventTypeTemperature = 15,
    kIOHIDEventFieldTemperatureLevel = (kIOHIDEventTypeTemperature << 16)
};

/// Creates an IOHIDEventSystemClient capable of matching and reading HID service events.
IOHIDEventSystemClientRef _Nullable IOHIDEventSystemClientCreate(CFAllocatorRef _Nullable allocator);

/// Filters the services returned by IOHIDEventSystemClientCopyServices.
void IOHIDEventSystemClientSetMatching(IOHIDEventSystemClientRef client, CFDictionaryRef _Nullable matching);

/// Copies the latest event of the given type from a service client.
IOHIDEventRef _Nullable IOHIDServiceClientCopyEvent(
    IOHIDServiceClientRef service,
    int64_t type,
    int32_t options,
    int64_t timestamp
);

/// Extracts a floating-point field (such as Celsius temperature) from an IOHIDEvent.
double IOHIDEventGetFloatValue(IOHIDEventRef event, int32_t field);

CF_IMPLICIT_BRIDGING_DISABLED
CF_ASSUME_NONNULL_END
__END_DECLS

#endif /* HIDEventSystem_h */
