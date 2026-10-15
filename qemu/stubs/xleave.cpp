#define EXPORT __attribute__((visibility("default")))

class EXPORT XLeaveException {
public:
    virtual void ForceKeyFunction();
};

void XLeaveException::ForceKeyFunction() {}
