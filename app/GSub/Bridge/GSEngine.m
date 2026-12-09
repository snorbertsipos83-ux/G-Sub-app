// G-Sub: Objective-C híd a Chiaki Remote Play motorhoz.

#import "GSEngine.h"
#import <VideoToolbox/VideoToolbox.h>
#import <CoreMedia/CoreMedia.h>
#import <os/log.h>
#import <os/lock.h>

#include <chiaki/config.h>
#include <chiaki/common.h>
#include <chiaki/log.h>
#include <chiaki/session.h>
#include <chiaki/regist.h>
#include <chiaki/discovery.h>
#include <chiaki/ios_bridge_helpers.h>
#include <stdlib.h>
#include <string.h>

static os_log_t gs_log(void) {
    static os_log_t log;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ log = os_log_create("hu.gsub.app", "engine"); });
    return log;
}

static ChiakiErrorCode gs_lib_init(void) {
    static ChiakiErrorCode result = CHIAKI_ERR_SUCCESS;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ result = chiaki_lib_init(); });
    return result;
}

static void gs_log_cb(ChiakiLogLevel level, const char *msg, void *user) {
    (void)user;
    os_log_with_type(gs_log(), level == CHIAKI_LOG_ERROR ? OS_LOG_TYPE_ERROR : OS_LOG_TYPE_DEFAULT,
                     "%{public}s", msg ? msg : "");
}

static void gs_log_init(ChiakiLog *log) {
    chiaki_log_init(log, CHIAKI_LOG_MASK_QUIET, gs_log_cb, NULL);
}

// MARK: - Konzol adatai

@implementation GSRegisteredConsole
@end

// MARK: - Párosítás

@interface GSRegistration () {
    ChiakiRegist _regist;
    ChiakiLog _log;
    BOOL _started;
    BOOL _finished;
    char *_host;
@public
    volatile int _stopping;
}
@property (nonatomic, copy) GSRegistCompletion completion;
@end

static void gs_regist_cb(ChiakiRegistEvent *event, void *user) {
    // Nem tartunk erős hivatkozást ezen a szálon: ha az utolsó elengedés itt történne, a párosítás
    // a saját szálát próbálná bevárni (ettől zárult be az app az első párosításnál).
    __unsafe_unretained GSRegistration *reg = (__bridge GSRegistration *)user;
    if (__atomic_load_n(&reg->_stopping, __ATOMIC_SEQ_CST)) return;
    void *token = (void *)CFBridgingRetain(reg);
    GSRegisteredConsole *console = nil;
    NSString *error = nil;
    switch (event->type) {
        case CHIAKI_REGIST_EVENT_TYPE_FINISHED_SUCCESS:
            if (event->registered_host) {
                ChiakiRegisteredHost *h = event->registered_host;
                console = [GSRegisteredConsole new];
                console.ps5 = chiaki_target_is_ps5(h->target);
                console.nickname = h->server_nickname[0]
                    ? ([[NSString alloc] initWithBytes:h->server_nickname
                                                length:strnlen(h->server_nickname, sizeof(h->server_nickname))
                                              encoding:NSUTF8StringEncoding] ?: @"PlayStation")
                    : @"PlayStation";
                console.registKey = [NSData dataWithBytes:h->rp_regist_key length:sizeof(h->rp_regist_key)];
                console.morning = [NSData dataWithBytes:h->rp_key length:sizeof(h->rp_key)];
                console.serverMac = [NSData dataWithBytes:h->server_mac length:sizeof(h->server_mac)];
            } else {
                error = @"A párosítás sikerült, de a konzol nem küldött adatokat.";
            }
            break;
        case CHIAKI_REGIST_EVENT_TYPE_FINISHED_FAILED:
            error = @"A párosítás nem sikerült. Ellenőrizd a konzol IP-címét és a 8 jegyű kódot, és hogy a kód még érvényes-e.";
            break;
        default:
            error = @"A párosítás megszakadt.";
            break;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        GSRegistration *owner = (GSRegistration *)CFBridgingRelease(token);
        GSRegistCompletion completion = owner.completion;
        owner.completion = nil;
        if (completion) completion(console, error);
    });
}

@implementation GSRegistration

- (instancetype)initWithHost:(NSString *)host
                         ps5:(BOOL)ps5
                   accountId:(NSData *)accountId
                         pin:(uint32_t)pin
                  completion:(GSRegistCompletion)completion {
    self = [super init];
    if (!self) return nil;
    _completion = [completion copy];
    gs_log_init(&_log);
    ChiakiErrorCode err = gs_lib_init();
    if (err == CHIAKI_ERR_SUCCESS && accountId.length != CHIAKI_PSN_ACCOUNT_ID_SIZE) {
        err = CHIAKI_ERR_INVALID_DATA;
    }
    if (err == CHIAKI_ERR_SUCCESS) {
        _host = strdup(host.UTF8String);
        ChiakiRegistInfo info;
        memset(&info, 0, sizeof(info));
        info.target = ps5 ? CHIAKI_TARGET_PS5_1 : CHIAKI_TARGET_PS4_10;
        info.host = _host;
        info.broadcast = false;
        info.psn_online_id = NULL;
        memcpy(info.psn_account_id, accountId.bytes, CHIAKI_PSN_ACCOUNT_ID_SIZE);
        info.pin = pin;
        info.holepunch_info = NULL;
        err = chiaki_regist_start(&_regist, &_log, &info, gs_regist_cb, (__bridge void *)self);
        _started = (err == CHIAKI_ERR_SUCCESS);
    }
    if (!_started) {
        NSString *message = [NSString stringWithFormat:@"A párosítás nem indult el (%s).", chiaki_error_string(err)];
        dispatch_async(dispatch_get_main_queue(), ^{
            GSRegistCompletion c = self.completion;
            self.completion = nil;
            if (c) c(nil, message);
        });
    }
    return self;
}

- (void)cancel {
    __atomic_store_n(&_stopping, 1, __ATOMIC_SEQ_CST);
    if (_started && !_finished) {
        _finished = YES;
        chiaki_regist_stop(&_regist);
        chiaki_regist_fini(&_regist);
    }
    self.completion = nil;
}

- (void)dealloc {
    __atomic_store_n(&_stopping, 1, __ATOMIC_SEQ_CST);
    if (_started && !_finished) {
        _finished = YES;
        chiaki_regist_stop(&_regist);
        chiaki_regist_fini(&_regist);
    }
    free(_host);
}

@end

// MARK: - Videó dekódolás (H.264, Annex B -> VideoToolbox)

static BOOL gs_next_nal(const uint8_t *data, size_t size, size_t *start_out, size_t *len_out) {
    size_t i = 0;
    while (i + 3 <= size) {
        size_t nal_start;
        if (data[i] == 0 && data[i + 1] == 0 && data[i + 2] == 1) nal_start = i + 3;
        else if (i + 4 <= size && data[i] == 0 && data[i + 1] == 0 && data[i + 2] == 0 && data[i + 3] == 1) nal_start = i + 4;
        else { i++; continue; }
        if (nal_start >= size) return NO;
        size_t j = nal_start;
        while (j + 3 <= size) {
            if (data[j] == 0 && data[j + 1] == 0 &&
                (data[j + 2] == 1 || (j + 4 <= size && data[j + 2] == 0 && data[j + 3] == 1))) break;
            j++;
        }
        size_t nal_end = (j + 3 <= size) ? j : size;
        if (nal_end == nal_start) { i = nal_start; continue; }
        *start_out = nal_start;
        *len_out = nal_end - nal_start;
        return YES;
    }
    return NO;
}

@interface GSStream () {
    ChiakiSession *_session;
    ChiakiLog _log;
    char *_host;
    BOOL _running;
    VTDecompressionSessionRef _decoder;
    CMVideoFormatDescriptionRef _format;
    int64_t _pts;
    os_unfair_lock _frameLock;
    CVPixelBufferRef _latest;
    uint64_t _decoded;
}
@property (nonatomic, copy) NSString *hostString;
@property (nonatomic, strong) GSRegisteredConsole *console;
@property (nonatomic, copy) NSData *accountId;
@property (nonatomic, assign) BOOL fullHD;
- (void)handleDecodedFrame:(CVImageBufferRef)image;
- (BOOL)feed:(const uint8_t *)buf size:(size_t)size;
- (void)reportState:(GSStreamState)state message:(nullable NSString *)message;
@end

static void gs_decode_output(void *ref, void *frame_ref, OSStatus status, VTDecodeInfoFlags flags,
                             CVImageBufferRef image, CMTime pts, CMTime duration) {
    (void)frame_ref; (void)flags; (void)pts; (void)duration;
    if (status != noErr || !image) return;
    [(__bridge GSStream *)ref handleDecodedFrame:image];
}

static bool gs_video_cb(uint8_t *buf, size_t buf_size, int32_t frames_lost, bool frame_recovered, void *user) {
    (void)frames_lost; (void)frame_recovered;
    return [(__bridge GSStream *)user feed:buf size:buf_size];
}

static void gs_event_cb(ChiakiEvent *event, void *user) {
    GSStream *stream = (__bridge GSStream *)user;
    switch (event->type) {
        case CHIAKI_EVENT_CONNECTED:
            [stream reportState:GSStreamStateConnected message:nil];
            break;
        case CHIAKI_EVENT_LOGIN_PIN_REQUEST:
            [stream reportState:GSStreamStateNeedsLoginPin
                        message:event->login_pin_request.pin_incorrect ? @"Hibás PIN-kód." : nil];
            break;
        case CHIAKI_EVENT_QUIT: {
            NSString *reason = event->quit.reason_str
                ? [NSString stringWithUTF8String:event->quit.reason_str]
                : [NSString stringWithUTF8String:chiaki_quit_reason_string(event->quit.reason)];
            if (event->quit.reason == CHIAKI_QUIT_REASON_SESSION_REQUEST_RP_IN_USE) {
                reason = @"A Remote Play már használatban van egy másik eszközön.";
            } else if (event->quit.reason == CHIAKI_QUIT_REASON_SESSION_REQUEST_CONNECTION_REFUSED ||
                       event->quit.reason == CHIAKI_QUIT_REASON_CTRL_CONNECTION_REFUSED) {
                reason = @"A konzol elutasította a kapcsolatot. Be van kapcsolva a Remote Play a konzolon?";
            } else if (event->quit.reason == CHIAKI_QUIT_REASON_STOPPED) {
                reason = @"A kapcsolat leállt.";
            }
            [stream reportState:GSStreamStateEnded message:reason];
            break;
        }
        default:
            break;
    }
}

@implementation GSStream

- (instancetype)initWithHost:(NSString *)host
                     console:(GSRegisteredConsole *)console
                   accountId:(NSData *)accountId
                      fullHD:(BOOL)fullHD {
    self = [super init];
    if (!self) return nil;
    _hostString = [host copy];
    _console = console;
    _accountId = [accountId copy];
    _fullHD = fullHD;
    _frameLock = OS_UNFAIR_LOCK_INIT;
    gs_log_init(&_log);
    return self;
}

- (uint64_t)decodedFrames { return _decoded; }

- (void)reportState:(GSStreamState)state message:(NSString *)message {
    dispatch_async(dispatch_get_main_queue(), ^{
        GSStreamStateHandler handler = self.stateHandler;
        if (handler) handler(state, message);
    });
}

- (BOOL)start:(NSString **)error {
    if (_running) return YES;
    ChiakiErrorCode err = gs_lib_init();
    if (err != CHIAKI_ERR_SUCCESS) {
        if (error) *error = [NSString stringWithFormat:@"A motor nem indult el (%s).", chiaki_error_string(err)];
        return NO;
    }
    if (_console.registKey.length < CHIAKI_SESSION_AUTH_SIZE || _console.morning.length < 0x10) {
        if (error) *error = @"Hiányoznak a párosítás adatai. Párosítsd újra a konzolt.";
        return NO;
    }
    _session = (ChiakiSession *)calloc(1, chiaki_session_get_sizeof());
    _host = strdup(_hostString.UTF8String);
    if (!_session || !_host) {
        if (error) *error = @"Nincs elég memória.";
        free(_session); _session = NULL; free(_host); _host = NULL;
        return NO;
    }

    ChiakiConnectInfo ci;
    memset(&ci, 0, sizeof(ci));
    ci.ps5 = _console.ps5;
    ci.host = _host;
    memcpy(ci.regist_key, _console.registKey.bytes, sizeof(ci.regist_key));
    memcpy(ci.morning, _console.morning.bytes, sizeof(ci.morning));
    chiaki_connect_video_profile_preset(&ci.video_profile,
        _fullHD ? CHIAKI_VIDEO_RESOLUTION_PRESET_1080p : CHIAKI_VIDEO_RESOLUTION_PRESET_720p,
        CHIAKI_VIDEO_FPS_PRESET_30);
    ci.video_profile.codec = CHIAKI_CODEC_H264;
    ci.video_profile_auto_downgrade = true;
    ci.enable_dualsense = false;
    // Hang nem kell: a játék hangja a tévén szól.
    ci.audio_video_disabled = CHIAKI_AUDIO_DISABLED;
    if (_accountId.length == CHIAKI_PSN_ACCOUNT_ID_SIZE) {
        memcpy(ci.psn_account_id, _accountId.bytes, CHIAKI_PSN_ACCOUNT_ID_SIZE);
    }
    ci.service_type = CHIAKI_SERVICE_TYPE_REMOTE_PLAY;

    err = chiaki_session_init(_session, &ci, &_log);
    if (err != CHIAKI_ERR_SUCCESS) {
        if (error) *error = [NSString stringWithFormat:@"A kapcsolat előkészítése nem sikerült (%s).", chiaki_error_string(err)];
        free(_session); _session = NULL; free(_host); _host = NULL;
        return NO;
    }
    chiaki_session_set_event_cb_ex(_session, gs_event_cb, (__bridge void *)self);
    chiaki_session_set_video_sample_cb_ex(_session, gs_video_cb, (__bridge void *)self);

    err = chiaki_session_start(_session);
    if (err != CHIAKI_ERR_SUCCESS) {
        if (error) *error = [NSString stringWithFormat:@"A kapcsolat nem indult el (%s).", chiaki_error_string(err)];
        chiaki_session_fini(_session);
        free(_session); _session = NULL; free(_host); _host = NULL;
        return NO;
    }
    _running = YES;
    [self reportState:GSStreamStateConnecting message:nil];
    return YES;
}

- (void)stop {
    if (!_running) return;
    _running = NO;
    chiaki_session_stop(_session);
    chiaki_session_join(_session);
    chiaki_session_fini(_session);
    free(_session); _session = NULL;
    free(_host); _host = NULL;
    [self resetDecoder];
    os_unfair_lock_lock(&_frameLock);
    if (_latest) { CVPixelBufferRelease(_latest); _latest = NULL; }
    os_unfair_lock_unlock(&_frameLock);
}

- (void)dealloc {
    [self stop];
}

- (void)sendLoginPin:(NSString *)pin {
    if (!_running) return;
    NSData *data = [pin dataUsingEncoding:NSASCIIStringEncoding];
    chiaki_session_set_login_pin(_session, data.bytes, data.length);
}

- (CVPixelBufferRef)copyLatestFrame {
    os_unfair_lock_lock(&_frameLock);
    CVPixelBufferRef frame = _latest ? CVPixelBufferRetain(_latest) : NULL;
    os_unfair_lock_unlock(&_frameLock);
    return frame;
}

- (void)resetDecoder {
    if (_decoder) {
        VTDecompressionSessionWaitForAsynchronousFrames(_decoder);
        VTDecompressionSessionInvalidate(_decoder);
        CFRelease(_decoder);
        _decoder = NULL;
    }
    if (_format) { CFRelease(_format); _format = NULL; }
}

- (BOOL)updateFormat:(const uint8_t *)buf size:(size_t)size {
    const uint8_t *sps = NULL, *pps = NULL;
    size_t sps_len = 0, pps_len = 0, off = 0, start, len;
    while (gs_next_nal(buf + off, size - off, &start, &len)) {
        const uint8_t *nal = buf + off + start;
        uint8_t type = nal[0] & 0x1f;
        if (type == 7) { sps = nal; sps_len = len; }
        else if (type == 8) { pps = nal; pps_len = len; }
        off += start + len;
    }
    if (!sps || !pps) return _format != NULL;
    const uint8_t *sets[2] = { sps, pps };
    size_t sizes[2] = { sps_len, pps_len };
    CMVideoFormatDescriptionRef format = NULL;
    if (CMVideoFormatDescriptionCreateFromH264ParameterSets(kCFAllocatorDefault, 2, sets, sizes, 4, &format) != noErr) {
        return _format != NULL;
    }
    if (_format && CMFormatDescriptionEqual(_format, format) && _decoder) {
        CFRelease(format);
        return YES;
    }
    [self resetDecoder];
    _format = format;
    NSDictionary *attrs = @{
        (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange),
        (id)kCVPixelBufferIOSurfacePropertiesKey: @{}
    };
    VTDecompressionOutputCallbackRecord cb = { gs_decode_output, (__bridge void *)self };
    OSStatus status = VTDecompressionSessionCreate(kCFAllocatorDefault, _format, NULL,
                                                   (__bridge CFDictionaryRef)attrs, &cb, &_decoder);
    if (status != noErr) {
        os_log_error(gs_log(), "VTDecompressionSessionCreate: %d", (int)status);
        _decoder = NULL;
        return NO;
    }
    return YES;
}

- (BOOL)feed:(const uint8_t *)buf size:(size_t)size {
    if (!buf || size == 0) return true;
    BOOL has_params = NO, has_slice = NO;
    size_t off = 0, start, len;
    while (gs_next_nal(buf + off, size - off, &start, &len)) {
        uint8_t type = buf[off + start] & 0x1f;
        if (type == 7 || type == 8) has_params = YES;
        else if (type == 1 || type == 5) has_slice = YES;
        off += start + len;
    }
    if (has_params && ![self updateFormat:buf size:size]) return NO;
    if (!has_slice) return YES;
    if (!_decoder) return NO; // kulcskockát kér

    NSMutableData *avcc = [NSMutableData dataWithCapacity:size + 64];
    off = 0;
    while (gs_next_nal(buf + off, size - off, &start, &len)) {
        uint8_t type = buf[off + start] & 0x1f;
        if (type != 7 && type != 8) {
            uint32_t be = CFSwapInt32HostToBig((uint32_t)len);
            [avcc appendBytes:&be length:4];
            [avcc appendBytes:buf + off + start length:len];
        }
        off += start + len;
    }
    if (avcc.length < 5) return YES;

    void *copy = CFAllocatorAllocate(kCFAllocatorDefault, avcc.length, 0);
    if (!copy) return YES;
    memcpy(copy, avcc.bytes, avcc.length);
    CMBlockBufferRef block = NULL;
    if (CMBlockBufferCreateWithMemoryBlock(kCFAllocatorDefault, copy, avcc.length, kCFAllocatorDefault,
                                           NULL, 0, avcc.length, 0, &block) != noErr) {
        CFAllocatorDeallocate(kCFAllocatorDefault, copy);
        return YES;
    }
    CMSampleTimingInfo timing = { kCMTimeInvalid, CMTimeMake(_pts++, 30), kCMTimeInvalid };
    size_t sample_size = avcc.length;
    CMSampleBufferRef sample = NULL;
    OSStatus status = CMSampleBufferCreate(kCFAllocatorDefault, block, true, NULL, NULL, _format,
                                           1, 1, &timing, 1, &sample_size, &sample);
    CFRelease(block);
    if (status != noErr || !sample) return YES;
    status = VTDecompressionSessionDecodeFrame(_decoder, sample, 0, NULL, NULL);
    CFRelease(sample);
    if (status == kVTInvalidSessionErr) {
        [self resetDecoder];
        return NO;
    }
    return status == noErr;
}

- (void)handleDecodedFrame:(CVImageBufferRef)image {
    os_unfair_lock_lock(&_frameLock);
    if (_latest) CVPixelBufferRelease(_latest);
    _latest = CVPixelBufferRetain(image);
    os_unfair_lock_unlock(&_frameLock);

    _decoded++;
    if (_decoded == 1) [self reportState:GSStreamStateStreaming message:nil];

    AVSampleBufferDisplayLayer *layer = self.displayLayer;
    if (!layer) return;
    CVPixelBufferRef transformed = NULL;
    CVPixelBufferRef (^transform)(CVPixelBufferRef) = self.frameTransform;
    if (transform) transformed = transform(image);
    CVImageBufferRef shown = transformed ? transformed : image;
    CMVideoFormatDescriptionRef desc = NULL;
    if (CMVideoFormatDescriptionCreateForImageBuffer(kCFAllocatorDefault, shown, &desc) != noErr) {
        if (transformed) CVPixelBufferRelease(transformed);
        return;
    }
    CMSampleTimingInfo timing = { kCMTimeInvalid, CMTimeMake((int64_t)_decoded, 30), kCMTimeInvalid };
    CMSampleBufferRef sample = NULL;
    OSStatus status = CMSampleBufferCreateReadyWithImageBuffer(kCFAllocatorDefault, shown, desc, &timing, &sample);
    CFRelease(desc);
    if (transformed) CVPixelBufferRelease(transformed);
    if (status != noErr || !sample) return;
    CFArrayRef attachments = CMSampleBufferGetSampleAttachmentsArray(sample, true);
    if (attachments && CFArrayGetCount(attachments) > 0) {
        CFMutableDictionaryRef dict = (CFMutableDictionaryRef)CFArrayGetValueAtIndex(attachments, 0);
        CFDictionarySetValue(dict, kCMSampleAttachmentKey_DisplayImmediately, kCFBooleanTrue);
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        if (layer.status == AVQueuedSampleBufferRenderingStatusFailed) [layer flush];
        [layer enqueueSampleBuffer:sample];
        CFRelease(sample);
    });
}

@end

// MARK: - Felébresztés

@implementation GSEngine

+ (BOOL)wakeHost:(NSString *)host console:(GSRegisteredConsole *)console {
    if (gs_lib_init() != CHIAKI_ERR_SUCCESS) return NO;
    char key[CHIAKI_SESSION_AUTH_SIZE + 1] = { 0 };
    memcpy(key, console.registKey.bytes, MIN(console.registKey.length, (NSUInteger)CHIAKI_SESSION_AUTH_SIZE));
    uint64_t credential = (uint64_t)strtoull(key, NULL, 16);
    ChiakiLog log;
    gs_log_init(&log);
    return chiaki_discovery_wakeup(&log, NULL, host.UTF8String, credential, console.ps5) == CHIAKI_ERR_SUCCESS;
}

@end
