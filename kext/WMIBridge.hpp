#pragma once
#include <IOKit/IOService.h>
#include <IOKit/IOUserClient.h>
#include <IOKit/acpi/IOACPIPlatformDevice.h>

// Acer "gaming interface" GUID (WMID_GUID4 in Linux acer-wmi),
// 7A4DDFE7-5B5D-40B4-8595-4408E0CC7F56 in _WDG binary layout.
static const uint8_t kAcerGamingGUID[16] = {
    0xE7, 0xDF, 0x4D, 0x7A, 0x5D, 0x5B, 0xB4, 0x40,
    0x85, 0x95, 0x44, 0x08, 0xE0, 0xCC, 0x7F, 0x56};

// Acer WMI event GUID (ACERWMID_EVENT_GUID): hotkeys, including the turbo key.
// 676AA15E-6A47-4D9F-A2CC-1E6D18D14026
static const uint8_t kAcerEventGUID[16] = {
    0x5E, 0xA1, 0x6A, 0x67, 0x47, 0x6A, 0x9F, 0x4D,
    0xA2, 0xCC, 0x1E, 0x6D, 0x18, 0xD1, 0x40, 0x26};

// Message sent to user-space interest notifiers when a WMI event arrives.
// Argument: (function << 24) | (key_num << 16) | device_state.
#define kPredatorWMIEventMessage iokit_vendor_specific_msg(0x51)

class PredatorWMIBridge : public IOService {
    OSDeclareDefaultStructors(PredatorWMIBridge)
public:
    IOService *probe(IOService *provider, SInt32 *score) override;
    bool start(IOService *provider) override;
    void stop(IOService *provider) override;
    IOReturn message(UInt32 type, IOService *provider, void *argument) override;
    // Calls WMxx(instance 0, methodId, input buffer).
    IOReturn callGamingMethod(uint32_t methodId, const uint8_t *in, uint32_t inLen,
                              uint64_t *out, uint32_t *outType);
private:
    IOACPIPlatformDevice *fDevice = nullptr;
    char fMethodName[5] = {0};
    int fEventNotifyId = -1;     // notify code of the Acer event GUID, -1 if absent
    uint32_t fEventCount = 0;
    IOLock *fLock = nullptr;
    bool findGamingObject(IOACPIPlatformDevice *dev, char name[5], OSArray *report, int *eventId = nullptr);
};

class PredatorWMIUserClient : public IOUserClient {
    OSDeclareDefaultStructors(PredatorWMIUserClient)
public:
    bool initWithTask(task_t owningTask, void *securityID, UInt32 type,
                      OSDictionary *properties) override;
    bool start(IOService *provider) override;
    IOReturn clientClose() override;
    IOReturn externalMethod(uint32_t selector, IOExternalMethodArguments *args,
                            IOExternalMethodDispatch *dispatch, OSObject *target,
                            void *reference) override;
private:
    PredatorWMIBridge *fBridge = nullptr;
};
