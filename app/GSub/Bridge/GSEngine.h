// G-Sub: Objective-C híd a Chiaki Remote Play motorhoz.
// Szabály: a ChiakiSession mezőihez innen soha nem nyúlunk közvetlenül,
// csak a motor _ex() segédfüggvényein keresztül (eltérő struktúra-elrendezés miatt).

#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreVideo/CoreVideo.h>

NS_ASSUME_NONNULL_BEGIN

/// Sikeres párosítás eredménye: ezzel lehet később csatlakozni.
@interface GSRegisteredConsole : NSObject
@property (nonatomic, assign) BOOL ps5;
@property (nonatomic, copy) NSString *nickname;
@property (nonatomic, copy) NSData *registKey;  // 16 bájt
@property (nonatomic, copy) NSData *morning;    // 16 bájt (rp_key)
@property (nonatomic, copy) NSData *serverMac;  // 6 bájt
@end

typedef void (^GSRegistCompletion)(GSRegisteredConsole * _Nullable console, NSString * _Nullable error);

/// Párosítás a konzollal (a konzolon megjelenő 8 jegyű kóddal).
@interface GSRegistration : NSObject
- (instancetype)initWithHost:(NSString *)host
                         ps5:(BOOL)ps5
                   accountId:(NSData *)accountId
                         pin:(uint32_t)pin
                  completion:(GSRegistCompletion)completion;
- (void)cancel;
@end

typedef NS_ENUM(NSInteger, GSStreamState) {
    GSStreamStateConnecting = 0,
    GSStreamStateConnected = 1,
    GSStreamStateStreaming = 2,
    GSStreamStateNeedsLoginPin = 3,
    GSStreamStateEnded = 4,
};

typedef void (^GSStreamStateHandler)(GSStreamState state, NSString * _Nullable message);

/// Remote Play kapcsolat: képet fogad, VideoToolbox-szal dekódol.
@interface GSStream : NSObject

@property (nonatomic, strong, nullable) AVSampleBufferDisplayLayer *displayLayer;
@property (nonatomic, copy, nullable) GSStreamStateHandler stateHandler;
@property (nonatomic, readonly) uint64_t decodedFrames;
/// Ha be van állítva, minden megjelenítendő képkockát átalakíthat (pl. ráégetett felirat a kép-a-képben módhoz).
/// +1-es (megtartott) képpuffert ad vissza, vagy NULL-t, ha az eredeti kép maradjon.
@property (atomic, copy, nullable) CVPixelBufferRef _Nullable (^frameTransform)(CVPixelBufferRef frame);

- (instancetype)initWithHost:(NSString *)host
                     console:(GSRegisteredConsole *)console
                   accountId:(NSData *)accountId
                   fullHD:(BOOL)fullHD;

- (BOOL)start:(NSString * _Nullable * _Nullable)error;
- (void)stop;
- (void)sendLoginPin:(NSString *)pin;

/// A legutóbb dekódolt képkocka másolata (a felirat-felismeréshez). A hívó engedi el (CVPixelBufferRelease).
- (nullable CVPixelBufferRef)copyLatestFrame CF_RETURNS_RETAINED;

@end

@interface GSEngine : NSObject
/// Felébreszti a pihenő módban lévő konzolt.
+ (BOOL)wakeHost:(NSString *)host console:(GSRegisteredConsole *)console;
@end

NS_ASSUME_NONNULL_END
