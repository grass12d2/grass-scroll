// Private IOKit and CoreGraphics functions used by the scroll direction reverser.
// Adapted from Scroll Reverser by Nicholas Moore (Apache License 2.0), see NOTICE.

#import <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CoreGraphics.h>

// The HID event inside a scroll event. Declared as a CF type so Swift manages its memory.
typedef struct CF_BRIDGED_TYPE(id) __IOHIDEvent *IOHIDEventRef;

typedef uint32_t IOHIDEventField;
typedef uint64_t IOHIDEventSenderID;

// kIOHIDEventTypeScroll is 6, and a type's fields start at type << 16.
static const IOHIDEventField kGrassScrollHIDEventFieldScrollX = (6 << 16) | 0;
static const IOHIDEventField kGrassScrollHIDEventFieldScrollY = (6 << 16) | 1;

double IOHIDEventGetFloatValue(IOHIDEventRef _Nonnull event, IOHIDEventField field);
void IOHIDEventSetFloatValue(IOHIDEventRef _Nonnull event, IOHIDEventField field, double value);

// The registry entry ID of the IOHIDEventService that sent the event, or 0 if there is none.
IOHIDEventSenderID IOHIDEventGetSenderID(IOHIDEventRef _Nonnull event);

IOHIDEventRef _Nullable CGEventCopyIOHIDEvent(CGEventRef _Nonnull event) CF_RETURNS_RETAINED;
