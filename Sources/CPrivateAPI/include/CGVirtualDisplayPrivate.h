// CGVirtualDisplayPrivate.h
// Verified against macOS 27.2 (Apple Silicon) CoreGraphics ObjC runtime metadata,
// with patterns adapted from didriksg/Crisp (MIT) and sammcj/force-hidpi (MIT).

#ifndef CGVirtualDisplayPrivate_h
#define CGVirtualDisplayPrivate_h

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN

// MARK: - CoreGraphics Private Virtual Display API

@class CGVirtualDisplay;

@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(unsigned int)width
                       height:(unsigned int)height
                  refreshRate:(double)refreshRate;
- (instancetype)initWithWidth:(unsigned int)width
                       height:(unsigned int)height
                  refreshRate:(double)refreshRate
             transferFunction:(unsigned int)transferFunction;
@property (readonly, nonatomic) unsigned int width;
@property (readonly, nonatomic) unsigned int height;
@property (readonly, nonatomic) double refreshRate;
@property (nonatomic) unsigned int transferFunction;
@end

@interface CGVirtualDisplaySettings : NSObject
@property (retain, nonatomic) NSArray<CGVirtualDisplayMode *> *modes;
@property (nonatomic) unsigned int hiDPI;
@property (nonatomic) unsigned int rotation;
@property (nonatomic) BOOL isReference;
@property (nonatomic) double refreshDeadline;
@end

@interface CGVirtualDisplayDescriptor : NSObject
@property (nonatomic) unsigned int vendorID;
@property (nonatomic) unsigned int productID;
@property (nonatomic) unsigned int serialNumber;
@property (nonatomic) unsigned int serialNum;
@property (retain, nonatomic) NSString *name;
@property (nonatomic) CGSize sizeInMillimeters;
@property (nonatomic) unsigned int maxPixelsWide;
@property (nonatomic) unsigned int maxPixelsHigh;
@property (nonatomic) CGPoint redPrimary;
@property (nonatomic) CGPoint greenPrimary;
@property (nonatomic) CGPoint bluePrimary;
@property (nonatomic) CGPoint whitePoint;
@property (retain, nonatomic) dispatch_queue_t queue;
@property (copy, nonatomic, nullable) void (^terminationHandler)(CGVirtualDisplay *display, id _Nullable info);
@property (readonly, nonatomic, nullable) NSDictionary *displayInfo;
- (void)setDisplayInfoValue:(id)value forKey:(NSString *)key;
@end

@interface CGVirtualDisplay : NSObject
@property (readonly, nonatomic) unsigned int displayID;
@property (readonly, nonatomic) unsigned int vendorID;
@property (readonly, nonatomic) unsigned int productID;
@property (readonly, nonatomic) unsigned int serialNumber;
@property (readonly, nonatomic) NSString *name;
@property (readonly, nonatomic) CGSize sizeInMillimeters;
@property (readonly, nonatomic) unsigned int maxPixelsWide;
@property (readonly, nonatomic) unsigned int maxPixelsHigh;
@property (readonly, nonatomic) CGPoint redPrimary;
@property (readonly, nonatomic) CGPoint greenPrimary;
@property (readonly, nonatomic) CGPoint bluePrimary;
@property (readonly, nonatomic) CGPoint whitePoint;
@property (readonly, nonatomic) unsigned int hiDPI;
@property (readonly, nonatomic) unsigned int rotation;
@property (readonly, nonatomic) NSArray<CGVirtualDisplayMode *> *modes;
- (nullable instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)descriptor;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)settings;
@end

// MARK: - CGSDisplayModeDescription (reverse-engineered layout verified on macOS 14-27)

typedef struct {
    uint32_t modeNumber;   // 0
    uint32_t flags;        // 4  (bit 0x40000000 = unusable)
    uint32_t width;        // 8  logical width
    uint32_t height;       // 12 logical height
    uint32_t depth;        // 16
    uint32_t dc2[42];      // 20
    uint16_t dc3;          // 188
    uint16_t freq;         // 190 refresh in Hz
    uint32_t dc4[4];       // 192
    float    density;      // 208 backing scale (2.0 = HiDPI)
} VDSCGSDisplayModeDescription;

// Helpers to safely fetch CoreDisplay info dictionary via runtime dlsym
CFDictionaryRef _Nullable VDSCopyCoreDisplayInfoDictionary(CGDirectDisplayID displayID);

NS_ASSUME_NONNULL_END

#endif /* CGVirtualDisplayPrivate_h */
