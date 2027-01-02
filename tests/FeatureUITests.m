#import "DARFeatures.h"
#import "DARLoginDiagnostics.h"
#import <libkern/OSByteOrder.h>
#import "DARImageSave.h"
#import "PhotoFixture.h"
#import "DAROptions.h"
#import "DARAudio.h"
#import "DARTts.h"
#import "DARRuntime.h"
#import <CoreMedia/CoreMedia.h>
#import <ImageIO/ImageIO.h>
#import <Photos/Photos.h>
#import <objc/message.h>
#include <math.h>
extern void DARFeatureAssert(BOOL,NSString *);
extern void DARRunNotificationTests(void);
extern void DARRunPushBindingTests(void);
static void FCheck(BOOL condition,NSString *message) { DARFeatureAssert(condition,message); }
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
static NSInteger LoginCentralCalls,Login1049Calls,LoginDecisionCalls;
static id LoginObservedError,LoginObservedParameters,LoginObservedResponse,LoginObservedDecision;
@interface IESAccountErrorHandler : NSObject
- (void)handleError:(id)error extraParams:(id)parameters response:(id)response completion:(void(^)(NSString *))completion;
- (void)process1049Error:(id)error fullData:(id)data completion:(void(^)(NSString *))completion;
@end
@implementation IESAccountErrorHandler
- (void)handleError:(id)error extraParams:(id)parameters response:(id)response completion:(void(^)(NSString *))completion {
    LoginCentralCalls++;LoginObservedError=error;LoginObservedParameters=parameters;LoginObservedResponse=response;
    if(completion)completion(@"central-original");
}
- (void)process1049Error:(id)error fullData:(id)data completion:(void(^)(NSString *))completion {
    Login1049Calls++;LoginObservedError=error;LoginObservedResponse=data;if(completion)completion(@"1049-original");
}
@end
@interface IESAccountIdentityVerificationDecisionDispatcher : NSObject
+ (void)showForceUpdateDecision:(id)decision completion:(void(^)(NSString *))completion;
@end
@implementation IESAccountIdentityVerificationDecisionDispatcher
+ (void)showForceUpdateDecision:(id)decision completion:(void(^)(NSString *))completion {
    LoginDecisionCalls++;LoginObservedDecision=decision;if(completion)completion(@"decision-original");
}
@end
static NSInteger LoginUpgradePanelCalls;
static NSArray *LoginUpgradePanelArguments;
@interface AWEAccountForceUpgradeManager : NSObject
- (void)showIdentityUpgradeAPPPanelWithTitle:(id)title message:(id)message confirmTitle:(id)confirm cancelTitle:(id)cancel onViewController:(id)controller;
@end
@implementation AWEAccountForceUpgradeManager
- (void)showIdentityUpgradeAPPPanelWithTitle:(id)title message:(id)message confirmTitle:(id)confirm cancelTitle:(id)cancel onViewController:(id)controller {
    LoginUpgradePanelCalls++;LoginUpgradePanelArguments=@[title,message,confirm,cancel,controller];
}
@end
static void DiagnosticPut32(NSMutableData *data,NSUInteger offset,uint32_t value,BOOL big) {
    uint32_t encoded=big?OSSwapHostToBigInt32(value):OSSwapHostToLittleInt32(value);
    [data replaceBytesInRange:NSMakeRange(offset,4) withBytes:&encoded];
}
static NSData *DiagnosticExecutable(NSDictionary *entitlements) {
    NSData *xml=[NSPropertyListSerialization dataWithPropertyList:entitlements format:NSPropertyListXMLFormat_v1_0 options:0 error:NULL];
    NSMutableData *data=[NSMutableData dataWithLength:64+28+xml.length];
    DiagnosticPut32(data,0,0xfeedfacf,NO);DiagnosticPut32(data,16,1,NO);DiagnosticPut32(data,20,16,NO);
    DiagnosticPut32(data,32,0x1d,NO);DiagnosticPut32(data,36,16,NO);DiagnosticPut32(data,40,64,NO);DiagnosticPut32(data,44,(uint32_t)(28+xml.length),NO);
    DiagnosticPut32(data,64,0xfade0cc0,YES);DiagnosticPut32(data,68,(uint32_t)(28+xml.length),YES);DiagnosticPut32(data,72,1,YES);
    DiagnosticPut32(data,76,5,YES);DiagnosticPut32(data,80,20,YES);DiagnosticPut32(data,84,0xfade7171,YES);DiagnosticPut32(data,88,(uint32_t)(8+xml.length),YES);
    [data replaceBytesInRange:NSMakeRange(92,xml.length) withBytes:xml.bytes];return data;
}
static void TestLoginDiagnostics(void) {
    FCheck(DARInstallLoginDiagnostics() && DARInstallLoginDiagnostics(),@"login diagnostic hooks match observed ABI and install idempotently");
    NSDictionary *values=@{@"application-identifier":@"TEST.example.app",@"com.apple.developer.devicecheck.appattest-environment":@"production"};
    FCheck([DARDiagnosticEntitlements(DiagnosticExecutable(values)) isEqual:values],@"diagnostic reader extracts signed XML entitlement fields");
    FCheck(!DARDiagnosticEntitlements([NSData data]) && !DARDiagnosticEntitlements([@"invalid" dataUsingEncoding:NSUTF8StringEncoding]),@"missing and invalid diagnostic executable bytes fail safely");
    NSMutableData *malformed=[DiagnosticExecutable(values) mutableCopy];DiagnosticPut32(malformed,40,0xfffffff0,NO);
    FCheck(!DARDiagnosticEntitlements(malformed),@"diagnostic reader rejects out-of-range signature offsets");
    malformed=[DiagnosticExecutable(values) mutableCopy];DiagnosticPut32(malformed,80,0xfffffff0,YES);
    FCheck(!DARDiagnosticEntitlements(malformed),@"diagnostic reader rejects out-of-range entitlement blobs");
    NSError *error=[NSError errorWithDomain:@"AccountSDK.Test" code:1049 userInfo:@{NSLocalizedDescriptionKey:@"SECRET-OTP-554433",@"token":@"SECRET-TOKEN-abcdef"}];
    NSDictionary *parameters=@{@"phone":@"SECRET-PHONE-123"},*response=@{@"access_token":@"SECRET-ACCESS-token"};
    IESAccountErrorHandler *handler=[IESAccountErrorHandler new];__block NSInteger callbacks=0;
    [handler handleError:error extraParams:parameters response:response completion:^(NSString *result){FCheck([result isEqual:@"central-original"],@"central login diagnostic preserves original completion result");callbacks++;}];
    FCheck(LoginCentralCalls==1 && LoginObservedError==error && LoginObservedParameters==parameters && LoginObservedResponse==response && callbacks==1,@"login diagnostics forward all original objects and callbacks exactly once");
    [handler process1049Error:error fullData:response completion:^(NSString *result){FCheck([result isEqual:@"1049-original"],@"1049 diagnostic preserves original completion result");callbacks++;}];
    [IESAccountIdentityVerificationDecisionDispatcher showForceUpdateDecision:response completion:^(NSString *result){FCheck([result isEqual:@"decision-original"],@"force-update diagnostic preserves original completion result");callbacks++;}];
    FCheck(Login1049Calls==1 && LoginDecisionCalls==1 && LoginObservedDecision==response && callbacks==3,@"diagnostic routes do not skip error handling or force-update decisions");
    AWEAccountForceUpgradeManager *upgrade=[AWEAccountForceUpgradeManager new];
    NSArray *arguments=@[@"SECRET-title",@"SECRET-message",@"confirm",@"cancel",[NSObject new]];
    [upgrade showIdentityUpgradeAPPPanelWithTitle:arguments[0] message:arguments[1] confirmTitle:arguments[2] cancelTitle:arguments[3] onViewController:arguments[4]];
    FCheck(LoginUpgradePanelCalls==1 && [LoginUpgradePanelArguments isEqual:arguments],@"upgrade-panel observation forwards all original UI arguments exactly once");
    NSString *report=DARLoginDiagnosticReport();
    FCheck([report containsString:@"观察点：4/4"] && [report containsString:@"宿主展示账户升级弹窗"],@"diagnostic report includes installation status and the actual upgrade UI path");
    FCheck([report containsString:@"code=1049"] && [report containsString:@"进入身份验证强制更新路径"],@"login report distinguishes actual numeric errors from routing decisions");
    FCheck(![report containsString:@"SECRET-"],@"login report never captures phone OTP error text or token payloads");
    for(NSInteger i=0;i<20;i++)[handler handleError:[NSError errorWithDomain:@"Bounded.Test" code:9000+i userInfo:nil] extraParams:nil response:nil completion:nil];
    report=DARLoginDiagnosticReport();
    FCheck(![report containsString:@"code=9000"] && [report containsString:@"code=9019"],@"diagnostic event history retains only the latest sixteen entries");
    NSString *before=DARLoginDiagnosticReport();[handler handleError:nil extraParams:nil response:nil completion:nil];
    FCheck([before isEqual:DARLoginDiagnosticReport()],@"nil errors are forwarded without generating misleading failure events");
}
static UIButton *FindLoginDiagnosticsButton(void) {
    NSMutableOrderedSet *windows=[NSMutableOrderedSet new];
    id legacy=DARGet(UIApplication.sharedApplication,@"windows");if([legacy isKindOfClass:NSArray.class])[windows addObjectsFromArray:legacy];
    for(UIScene *scene in UIApplication.sharedApplication.connectedScenes)if([scene isKindOfClass:UIWindowScene.class])[windows addObjectsFromArray:((UIWindowScene *)scene).windows];
    for(UIWindow *window in windows)if(!window.hidden && [window.accessibilityIdentifier isEqual:@"DAR.login.overlay"])
        for(UIView *view in window.rootViewController.view.subviews)if([view.accessibilityIdentifier isEqual:@"DAR.login.diagnostics"])return (UIButton *)view;
    return nil;
}
@interface AWESettingItemModel : NSObject
@property(copy)NSString *identifier,*title,*subTitle,*svgIconImageName;
@property NSInteger cellType;
@property BOOL isEnable;
@property(copy)void(^cellTappedBlock)(void);
@end
@implementation AWESettingItemModel
@end
@interface AWESettingSectionModel : NSObject
@property(copy)NSString *identifier;
@property(strong)NSArray *itemArray;
@end
@implementation AWESettingSectionModel
@end
@interface AWESettingsViewModel : NSObject
@property(strong)NSArray *sectionDataArray;
@property(weak)id controllerDelegate;
@end
@implementation AWESettingsViewModel
@end
@interface AWELongPressPanelBaseViewModel : NSObject
@property(strong)id awemeModel;
@property NSUInteger actionType;
@property(copy)NSString *duxIconName,*describeString;
@property(copy)void(^action)(void);
@end
@implementation AWELongPressPanelBaseViewModel
@end
@interface AWELongPressPanelViewGroupModel : NSObject
@property NSUInteger groupType;
@property BOOL isModern;
@property(strong)NSArray *groupArr;
@end
@implementation AWELongPressPanelViewGroupModel
@end
@interface AWEModernLongPressPanelTableViewController : NSObject
@property(strong)NSArray *dataArray;
@property(strong)id awemeModel;
@end
@implementation AWEModernLongPressPanelTableViewController
@end
@interface AWELongPressPanelTableViewController : NSObject
@property(strong)NSArray *dataArray;
@property(strong)id awemeModel;
@end
@implementation AWELongPressPanelTableViewController
@end
@interface FeatureModel : NSObject
@property(copy)NSString *cityCode,*ipAttribution;
@property(strong)NSArray *albumImages,*watermarkFreeUrlList,*urlList;
@property NSInteger currentImageIndex;
@end
@implementation FeatureModel
@end
@interface FeatureImageURL : NSObject
@property(nonatomic,strong) NSArray *originURLList;
@end
@implementation FeatureImageURL
@end
@interface AWECommentImageModel : NSObject
@property(nonatomic,strong) FeatureImageURL *originUrl,*nativeDownload;
- (id)downloadUrl;
@end
@implementation AWECommentImageModel
- (id)downloadUrl {return self.nativeDownload;}
@end
@interface AWEPlayInteractionTimestampElement : NSObject
@property(strong)UILabel *timestampLabel;
@property(strong)FeatureModel *model;
+ (BOOL)shouldActiveWithData:(id)data context:(id)context;
@end
@implementation AWEPlayInteractionTimestampElement
+ (BOOL)shouldActiveWithData:(__unused id)data context:(__unused id)context {return NO;}
@end
@interface FeatureRecorder : NSObject
@property(strong)NSURL *url;
@property double currentTime;
@property BOOL hasCancelled;
@end
@implementation FeatureRecorder
@end
@interface AWECommentAudioRecorderController : NSObject
@property NSInteger calls;
@property double observedDuration;
@property(strong)NSData *observedData;
- (void)audioRecorderDidFinishRecording:(id)recorder success:(BOOL)success error:(id)error;
@end
@implementation AWECommentAudioRecorderController
- (void)audioRecorderDidFinishRecording:(FeatureRecorder *)recorder success:(__unused BOOL)success error:(__unused id)error {
    self.calls++; self.observedDuration=recorder.currentTime;self.observedData=[NSData dataWithContentsOfURL:recorder.url];
}
@end
@interface AWEIMAudioRecordController : NSObject
@property NSInteger calls;
@property double observedDuration;
@property(strong)NSData *observedData;
- (void)audioRecorderDidFinishRecording:(id)recorder success:(BOOL)success action:(NSInteger)action error:(id)error;
- (void)sendRecordMessageIfNeededWithFilePath:(NSString *)path audioRecorder:(id)recorder;
@end
@implementation AWEIMAudioRecordController
- (void)audioRecorderDidFinishRecording:(FeatureRecorder *)recorder success:(__unused BOOL)success action:(__unused NSInteger)action error:(__unused id)error {
    self.calls++; self.observedDuration=recorder.currentTime;self.observedData=[NSData dataWithContentsOfURL:recorder.url];
}
- (void)sendRecordMessageIfNeededWithFilePath:(NSString *)path audioRecorder:(FeatureRecorder *)recorder {
    self.calls++; self.observedDuration=recorder.currentTime;self.observedData=[NSData dataWithContentsOfFile:path];
}
@end
@interface AWEIMConversationViewController : UIViewController
@end
@implementation AWEIMConversationViewController
@end
@interface AWECommentAudioUploadManager : NSObject
@property NSInteger calls;
@property(strong)NSData *observedData;
- (void)startUploadAudioWithFilePath:(NSString *)path;
@end
@implementation AWECommentAudioUploadManager
- (void)startUploadAudioWithFilePath:(NSString *)path {self.calls++;self.observedData=[NSData dataWithContentsOfFile:path];}
@end
@interface AWECommentAudioModel : NSObject
@property(copy)NSString *audioFilePath;
@property NSInteger duration;
@property double currentTime;
@end
@implementation AWECommentAudioModel
@end
@interface FeatureVoiceComment : NSObject
@property(nonatomic, strong) AWECommentAudioModel *audioModel;
@end
@implementation FeatureVoiceComment
@end

@interface AWECommentListAudioPlayerController : NSObject
@property(nonatomic) NSUInteger playCalls;
- (void)playAudioWithCommentModel:(FeatureVoiceComment *)comment startTime:(double)startTime audioEffectExternInfo:(id)effects;
@end
@implementation AWECommentListAudioPlayerController
- (void)playAudioWithCommentModel:(__unused FeatureVoiceComment *)comment startTime:(__unused double)startTime audioEffectExternInfo:(__unused id)effects {
    self.playCalls++;
}
@end

@interface FeatureAudioInput : AWECommentAudioModel
@end
@implementation FeatureAudioInput
@end
static NSInteger ModernUploadCalls;
static NSData *ModernUploadData;
static void RegisterModernUploader(void) {
    Class cls=objc_allocateClassPair(NSObject.class,"_TtC31AWECommentMediaManagerSwiftImpl27CommentMediaUploaderManager",0);
    IMP method=imp_implementationWithBlock(^id(__unused id self,FeatureAudioInput *input){
        ModernUploadCalls++;ModernUploadData=[NSData dataWithContentsOfFile:input.audioFilePath];return input;
    });
    class_addMethod(cls,NSSelectorFromString(@"audioUploader:"),method,"@24@0:8@16");objc_registerClassPair(cls);
}
@interface FeaturePhotoRequest : NSObject
@property(nonatomic,strong) NSDate *creationDate;
@property(nonatomic,strong) NSData *resource;
@property(nonatomic) NSUInteger dateWrites;
@property(nonatomic,strong) PHAssetResourceCreationOptions *resourceOptions;
@property(nonatomic) PHAssetResourceType resourceType;
- (void)addResourceWithType:(PHAssetResourceType)type data:(NSData *)data options:(PHAssetResourceCreationOptions *)options;
@end
@implementation FeaturePhotoRequest
- (void)setCreationDate:(NSDate *)date { _creationDate=date;_dateWrites++; }
- (void)addResourceWithType:(PHAssetResourceType)type data:(NSData *)data options:(PHAssetResourceCreationOptions *)options {self.resourceType=type;self.resource=data;self.resourceOptions=options;}
@end
static NSData *PhotoDateFixture(NSData *pixels,NSDictionary *exif,NSDictionary *tiff) {
    CGImageSourceRef source=CGImageSourceCreateWithData((__bridge CFDataRef)pixels,NULL);
    NSMutableData *data=[NSMutableData new];
    CGImageDestinationRef destination=CGImageDestinationCreateWithData((__bridge CFMutableDataRef)data,CFSTR("public.jpeg"),1,NULL);
    NSMutableDictionary *properties=[NSMutableDictionary new];
    if(exif)properties[(__bridge NSString *)kCGImagePropertyExifDictionary]=exif;
    if(tiff)properties[(__bridge NSString *)kCGImagePropertyTIFFDictionary]=tiff;
    CGImageDestinationAddImageFromSource(destination,source,0,(__bridge CFDictionaryRef)properties);
    BOOL saved=CGImageDestinationFinalize(destination);CFRelease(source);CFRelease(destination);
    FCheck(saved,@"capture-date fixture embeds real image metadata");return data;
}
static NSDate *UTCDate(NSInteger year,NSInteger month,NSInteger day,NSInteger hour,NSInteger minute,NSInteger second) {
    NSCalendar *calendar=[[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    calendar.timeZone=[NSTimeZone timeZoneForSecondsFromGMT:0];
    NSDateComponents *parts=[NSDateComponents new];parts.year=year;parts.month=month;parts.day=day;
    parts.hour=hour;parts.minute=minute;parts.second=second;return [calendar dateFromComponents:parts];
}
static NSData *OtherDateFixture(NSData *pixels,NSDictionary *iptc,NSString *path,NSString *value) {
    CGImageSourceRef source=CGImageSourceCreateWithData((__bridge CFDataRef)pixels,NULL);
    NSMutableData *data=[NSMutableData new];
    CGImageDestinationRef destination=CGImageDestinationCreateWithData((__bridge CFMutableDataRef)data,CFSTR("public.jpeg"),1,NULL);
    NSDictionary *properties=iptc?@{(__bridge NSString *)kCGImagePropertyIPTCDictionary:iptc}:@{};
    CGImageDestinationAddImageFromSource(destination,source,0,(__bridge CFDictionaryRef)properties);
    BOOL saved=CGImageDestinationFinalize(destination);CFRelease(source);CFRelease(destination);
    FCheck(saved,@"alternate date fixture writes real image metadata");return path?DARTestXMPJPEG(data,path,value):data;
}
static void TestOtherPhotoDates(NSData *pixels) {
    for(NSString *path in @[@"exif:DateTimeOriginal",@"photoshop:DateCreated"]) {
        NSData *xmp=OtherDateFixture(pixels,nil,path,@"2022-03-04T12:13:14.125+08:00");
        NSDate *expected=[UTCDate(2022,3,4,4,13,14) dateByAddingTimeInterval:0.125];
        NSDate *actual=DARPhotoCaptureDate(xmp);
        FCheck(actual && fabs([actual timeIntervalSinceDate:expected])<0.001,[NSString stringWithFormat:@"XMP capture date honors fractional seconds and timezone: %@ actual=%@ expected=%@",path,actual,expected]);
        NSDate *converted=DARPhotoCaptureDate(DARPhotoCompatibleJPEG(xmp));
        FCheck(converted && fabs([converted timeIntervalSinceDate:expected])<0.001,@"XMP capture date survives JPEG compatibility conversion");
    }
    NSData *iptc=OtherDateFixture(pixels,@{(__bridge NSString *)kCGImagePropertyIPTCDateCreated:@"20220304",(__bridge NSString *)kCGImagePropertyIPTCTimeCreated:@"121314+0800"},nil,nil);
    FCheck([DARPhotoCaptureDate(iptc) isEqual:UTCDate(2022,3,4,4,13,14)],@"IPTC original content date and time are recognized");
    FCheck(!DARPhotoCaptureDate(OtherDateFixture(pixels,nil,@"xmp:CreateDate",@"2022-03-04T12:13:14+08:00")),@"generic XMP file creation time is never treated as capture time");
    FCheck(!DARPhotoCaptureDate(OtherDateFixture(pixels,nil,@"photoshop:DateCreated",@"2023-02-29T12:13:14+08:00")),@"invalid XMP calendar dates are rejected");
}
static void TestPhotoCaptureDates(NSData *pixels) {
    NSString *dateKey=(__bridge NSString *)kCGImagePropertyExifDateTimeOriginal;
    NSString *offsetKey=(__bridge NSString *)kCGImagePropertyExifOffsetTimeOriginal;
    NSString *subKey=(__bridge NSString *)kCGImagePropertyExifSubsecTimeOriginal;
    NSData *original=PhotoDateFixture(pixels,@{dateKey:@"2020:02:29 12:34:56",offsetKey:@"+08:00",subKey:@"1234"},nil);
    NSDate *expected=[UTCDate(2020,2,29,4,34,56) dateByAddingTimeInterval:0.1234];
    NSDate *capture=DARPhotoCaptureDate(original);
    FCheck(capture && fabs([capture timeIntervalSinceDate:expected])<0.001,@"EXIF original capture date honors offset subsecond and leap day");
    NSData *converted=DARPhotoCompatibleJPEG(original);
    NSDate *convertedDate=DARPhotoCaptureDate(converted);
    FCheck(convertedDate && fabs([convertedDate timeIntervalSinceDate:expected])<0.001,@"JPEG compatibility conversion retains original capture date and timezone");
    FeaturePhotoRequest *request=[FeaturePhotoRequest new];
    DARConfigurePhotoRequest((PHAssetCreationRequest *)request,original,capture);
    FCheck(([request.resourceOptions.uniformTypeIdentifier isEqual:@"public.jpeg"] && [@[@"jpg",@"jpeg"] containsObject:request.resourceOptions.originalFilename.pathExtension]),@"Photos receives the actual JPEG type and filename extension");
    FCheck([request.creationDate isEqual:capture] && request.dateWrites==1 && request.resource==original && request.resourceType==PHAssetResourceTypePhoto,@"original Photos request sets capture date and keeps original bytes");
    FeaturePhotoRequest *retry=[FeaturePhotoRequest new];
    DARConfigurePhotoRequest((PHAssetCreationRequest *)retry,converted,capture);
    FCheck([retry.creationDate isEqual:capture] && retry.resource==converted,@"JPEG retry uses the same capture date for the Photos asset");
    NSData *negative=PhotoDateFixture(pixels,@{dateKey:@"2024:01:01 00:15:00",offsetKey:@"-05:30"},nil);
    FCheck([DARPhotoCaptureDate(negative) isEqual:UTCDate(2024,1,1,5,45,0)],@"negative half-hour timezone offsets are interpreted correctly");
    NSTimeZone *previous=NSTimeZone.defaultTimeZone;
    NSTimeZone.defaultTimeZone=[NSTimeZone timeZoneForSecondsFromGMT:8*3600];
    NSData *local=PhotoDateFixture(pixels,@{dateKey:@"2024:06:01 12:00:00"},nil);
    NSCalendar *systemCalendar=[[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    systemCalendar.timeZone=NSTimeZone.localTimeZone;
    NSDateComponents *localParts=[NSDateComponents new];localParts.year=2024;localParts.month=6;localParts.day=1;localParts.hour=12;
    NSDate *expectedLocal=[systemCalendar dateFromComponents:localParts];
    NSDate *localDate=DARPhotoCaptureDate(local);NSTimeZone.defaultTimeZone=previous;
    FCheck([localDate isEqual:expectedLocal],@"EXIF without timezone follows the device system timezone rather than an app override");
    for(NSDictionary *invalid in @[@{dateKey:@"0000:00:00 00:00:00"},@{dateKey:@"2023:02:29 12:00:00"},
                                  @{dateKey:@"2024:01:01 25:00:00"},@{dateKey:@"invalid"},
                                  @{dateKey:@"2024:01:01 00:00:00",offsetKey:@"+15:00"},
                                  @{dateKey:@"2024:01:01 00:00:00",offsetKey:@"+08:90"}]) {
        FCheck(!DARPhotoCaptureDate(PhotoDateFixture(pixels,invalid,nil)),[NSString stringWithFormat:@"invalid or empty capture timestamps are not used as photo dates: %@",invalid]);
    }
    NSData *edited=PhotoDateFixture(pixels,@{(__bridge NSString *)kCGImagePropertyExifDateTimeDigitized:@"2024:01:01 12:00:00"},
                                   @{(__bridge NSString *)kCGImagePropertyTIFFDateTime:@"2025:01:01 12:00:00"});
    FCheck(!DARPhotoCaptureDate(edited) && !DARPhotoCaptureDate(pixels) && !DARPhotoCaptureDate([NSData data]),@"edit digitization and missing dates never substitute for capture time");
    FeaturePhotoRequest *undated=[FeaturePhotoRequest new];
    DARConfigurePhotoRequest((PHAssetCreationRequest *)undated,pixels,nil);
    FCheck(!undated.dateWrites && undated.resource==pixels,@"undated image saves normally without overriding the system date");
}
static void TestImageSavePipeline(void(^completion)(void)) {
    UIImage *image=[[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(8,6)] imageWithActions:^(UIGraphicsImageRendererContext *context){
        CGContextSetFillColorWithColor(context.CGContext,UIColor.redColor.CGColor);CGContextFillRect(context.CGContext,CGRectMake(0,0,8,6));
    }];
    NSData *plain=UIImagePNGRepresentation(image);
    NSData *dated=PhotoDateFixture(plain,@{(__bridge NSString *)kCGImagePropertyExifDateTimeOriginal:@"2021:05:06 12:30:00",
                                         (__bridge NSString *)kCGImagePropertyExifOffsetTimeOriginal:@"+08:00"},nil);
    NSURL *url=[NSURL URLWithString:@"https://example.test/original"],*backup=[NSURL URLWithString:@"https://example.test/backup"];
    FeatureModel *model=[FeatureModel new];model.watermarkFreeUrlList=@[url.absoluteString,url.absoluteString,@"file:///bad"];
    model.urlList=@[@"//example.test/backup"];
    FCheck(([DAROriginalImageURLs(model) isEqual:@[url,backup]]),@"image candidates preserve no-watermark priority deduplicate and include backup hosts");
    NSURL *file=[[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
    [plain writeToURL:file atomically:YES];
    NSHTTPURLResponse *ok=[[NSHTTPURLResponse alloc] initWithURL:url statusCode:200 HTTPVersion:@"HTTP/1.1" headerFields:nil];
    NSError *error;
    FCheck([DARReadPhotoDownload(file,ok,nil,&error) isEqual:plain] && !error,@"download reader accepts real image bytes even without a URL extension or MIME type");
    NSHTTPURLResponse *denied=[[NSHTTPURLResponse alloc] initWithURL:url statusCode:403 HTTPVersion:@"HTTP/1.1" headerFields:nil];
    FCheck(!DARReadPhotoDownload(file,denied,nil,&error) && [error.localizedDescription containsString:@"403"],@"CDN denial reports HTTP status rather than silently saving zero");
    [@"<html>not an image</html>" writeToURL:file atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    FCheck(!DARReadPhotoDownload(file,ok,nil,&error) && [error.localizedDescription containsString:@"可解码"],@"HTTP success with a non-image payload reports decoding failure");
    [NSFileManager.defaultManager removeItemAtURL:file error:NULL];
    FCheck(!DARReadPhotoDownload(file,ok,nil,&error) && error!=nil,@"missing temporary download file reports a read failure");
    NSError *offline=[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil];
    FCheck(!DARReadPhotoDownload(nil,nil,offline,&error) && [error.localizedDescription containsString:@"-1009"],@"network failure retains its diagnostic code");
    __block NSUInteger fetches=0,writes=0;
    DARPhotoFetch fetch=^(NSURL *candidate,void(^done)(NSData *,NSError *)){
        fetches++;if([candidate isEqual:url])done(nil,offline);else done(dated,nil);
    };
    DARPhotoWrite writer=^(NSData *data,NSDate *date,void(^done)(BOOL,NSError *)){
        writes++;FCheck([date isEqual:UTCDate(2021,5,6,4,30,0)],@"capture date survives download fallback and JPEG retry");
        if(writes==1)done(NO,[NSError errorWithDomain:@"PHPhotosErrorDomain" code:3300 userInfo:nil]);
        else {FCheck(![data isEqual:dated] && DARPhotoCaptureDate(data)!=nil,@"Photos format rejection retries with a converted dated JPEG");done(YES,nil);}
    };
    DARSavePhotoCandidates(@[@[url,backup]],fetch,writer,^(NSUInteger saved,NSUInteger recognized,NSUInteger dates,NSError *failure){
        FCheck(NSThread.isMainThread && saved==1 && recognized==1 && dates==1 && !failure && fetches==2 && writes==2,@"failed primary CDN and original Photos write recover without duplicate saves or false error");
        DARPhotoFetch mixed=^(NSURL *candidate,void(^done)(NSData *,NSError *)){done([candidate isEqual:url]?dated:plain,nil);};
        DARPhotoWrite rejectDated=^(NSData *data,__unused NSDate *date,void(^done)(BOOL,NSError *)){
            if(DARPhotoCaptureDate(data))done(NO,[NSError errorWithDomain:@"PHPhotosErrorDomain" code:3311 userInfo:@{NSLocalizedDescriptionKey:@"相册写入失败（PHPhotosErrorDomain 3311）"}]);else done(YES,nil);
        };
        DARSavePhotoCandidates(@[@[url],@[backup],@[]],mixed,rejectDated,^(NSUInteger partial,NSUInteger identified,NSUInteger applied,NSError *partialError){
            FCheck(partial==1 && identified==1 && applied==0 && partialError!=nil,@"partial album failures do not stop later photos and recognition is independent of save success");
            DARSavePhotoCandidates(@[@[url]],mixed,rejectDated,^(NSUInteger zero,NSUInteger found,NSUInteger appliedZero,NSError *writeError){
                FCheck(!zero && found==1 && !appliedZero && [writeError.localizedDescription containsString:@"3311"],@"zero-saved result preserves the actual Photos error and independently recognized date");completion();
            });
        });
    });
}
static void TestSettingsIPMenus(void) {
    for(NSString *key in @[DAROptionIP,DAROptionAudioLibrary,DAROptionCommentAudio,DAROptionImages])DARSetOption(key,NO);
    RegisterModernUploader();
    FCheck(DARInstallFeatures(),@"all new feature hooks match observed ABI and install");
    FCheck(DARInstallFeatures(),@"feature hook installation is idempotent");
    DARSaveLastPlayedCommentAudio(^(NSError *error) {
        FCheck([error.localizedDescription containsString:@"先播放"], @"saving requires an observed voice comment");
    });
    FeatureVoiceComment *voiceComment = [FeatureVoiceComment new];
    voiceComment.audioModel = [AWECommentAudioModel new];
    voiceComment.audioModel.audioFilePath = @"https://example.test/voice.m4a";
    AWECommentListAudioPlayerController *commentPlayer = [AWECommentListAudioPlayerController new];
    [commentPlayer playAudioWithCommentModel:voiceComment startTime:0 audioEffectExternInfo:nil];
    FCheck(commentPlayer.playCalls == 1, @"audio observation preserves native playback");
    DARSaveLastPlayedCommentAudio(^(NSError *error) {
        FCheck([error.localizedDescription containsString:@"没有可读取"], @"a remote source is not imported as a local audio file");
    });
    AWECommentImageModel *commentImage=[AWECommentImageModel new];
    FeatureImageURL *origin=[FeatureImageURL new];origin.originURLList=@[@"https://example.test/comment-original.jpg"];
    FeatureImageURL *watermarked=[FeatureImageURL new];watermarked.originURLList=@[@"https://example.test/comment-watermarked.jpg"];
    commentImage.originUrl=origin;commentImage.nativeDownload=watermarked;
    DARSetOption(DAROptionCommentImages,NO);FCheck(commentImage.downloadUrl==watermarked,@"disabled comment image switch preserves native download");
    DARSetOption(DAROptionCommentImages,YES);FCheck(commentImage.downloadUrl==origin,@"comment image download selects originUrl instead of the watermarked download URL");
    origin.originURLList=@[@"file:///invalid"];FCheck(!commentImage.downloadUrl,@"missing comment originals do not silently save a watermarked fallback");
    DARSetOption(DAROptionCommentImages,NO);
    AWESettingsViewModel *settings=[AWESettingsViewModel new];settings.sectionDataArray=@[];
    NSArray *sections=settings.sectionDataArray;
    FCheck(sections.count==1,@"native settings receives plugin section");
    AWESettingItemModel *entry=[(AWESettingSectionModel *)sections.firstObject itemArray].firstObject;
    FCheck([entry.title isEqual:@"抖音增强"] && entry.cellTappedBlock!=nil,@"settings entry has a working tap action");
    FCheck(DARAugmentSettingsSections(sections,settings).count==1,@"settings entry is not duplicated");
    UITableViewController *plugin=[[NSClassFromString(@"DARSettingsController") alloc] init];[plugin loadViewIfNeeded];
    FCheck([plugin numberOfSectionsInTableView:plugin.tableView]==5,@"plugin settings groups cover features and login diagnostics");
    NSArray *rowCounts=@[@2,@1,@9,@2,@2];
    for(NSUInteger section=0;section<5;section++)FCheck([plugin tableView:plugin.tableView numberOfRowsInSection:section]==[rowCounts[section] integerValue],@"settings includes all individual switches and audio-library entry");
    UITableViewCell *diagnostics=[plugin tableView:plugin.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:4]];
    FCheck([diagnostics.textLabel.text isEqual:@"查看登录诊断"] && diagnostics.accessoryType==UITableViewCellAccessoryDisclosureIndicator,@"login diagnostics remain accessible through plugin settings");
    UITableViewCell *notifications=[plugin tableView:plugin.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:4]];
    FCheck([notifications.textLabel.text isEqual:@"消息通知修复"] && notifications.accessoryView==nil && notifications.accessoryType==UITableViewCellAccessoryDisclosureIndicator,@"notification repair is an action entry, not a feature toggle");
    UITableViewCell *option=[plugin tableView:plugin.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:1]];
    UISwitch *toggle=(UISwitch *)option.accessoryView;toggle.on=YES;[toggle sendActionsForControlEvents:UIControlEventValueChanged];
    FCheck(DAROptionEnabled(DAROptionIP),@"settings switch persists option state");
    FeatureModel *model=[FeatureModel new];model.cityCode=@"330100";model.ipAttribution=@"IP属地：浙江";
    FCheck([DARLocationForModel(model) isEqual:@"浙江 杭州"],@"offline city code resolves province and city");
    AWEPlayInteractionTimestampElement *element=[AWEPlayInteractionTimestampElement new];element.model=model;
    element.timestampLabel=[UILabel new];element.timestampLabel.text=@"2 小时前";
    FCheck([element.timestampLabel.text containsString:@"IP属地：浙江 杭州"],@"IP appears beside native timestamp");
    NSString *once=element.timestampLabel.text;FCheck([element.timestampLabel.text isEqual:once],@"repeated IP label reads do not append duplicates");
    DARSetOption(DAROptionIP,NO);
    FCheck([element.timestampLabel.text isEqual:@"2 小时前"],@"IP switch restores original timestamp");
    model.cityCode=@"invalid";model.ipAttribution=@"IP 属地：日本";
    FCheck([DARLocationForModel(model) isEqual:@"日本"],@"international IP attribution uses platform data without network lookups");
    DARSetOption(DAROptionIP,YES);
    FCheck([AWEPlayInteractionTimestampElement shouldActiveWithData:nil context:nil],@"IP option activates timestamp element");
    FeatureModel *image=[FeatureModel new];image.watermarkFreeUrlList=@[@"https://example.test/original.jpg"];image.urlList=@[@"https://example.test/display.jpg"];
    FCheck([DAROriginalImageURL(image).absoluteString isEqual:@"https://example.test/original.jpg"],@"original-image selector prefers watermarkFreeUrlList");
    FCheck(!DAROriginalImageURL([FeatureModel new]),@"missing image URLs safely produce no download action target");
    image.watermarkFreeUrlList=@[@"file:///unwanted"];
    FCheck([DAROriginalImageURL(image).absoluteString isEqual:@"https://example.test/display.jpg"],@"image URL fallback accepts only HTTP and HTTPS");
    UIGraphicsImageRendererFormat *format=[UIGraphicsImageRendererFormat defaultFormat];format.scale=1;
    UIImage *small=[[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(12,7) format:format] imageWithActions:^(UIGraphicsImageRendererContext *context){
        CGContextSetFillColorWithColor(context.CGContext,UIColor.blueColor.CGColor);CGContextFillRect(context.CGContext,CGRectMake(0,0,12,7));
    }];
    TestPhotoCaptureDates(UIImagePNGRepresentation(small));
    TestOtherPhotoDates(UIImagePNGRepresentation(small));
    NSData *jpeg=DARPhotoCompatibleJPEG(UIImagePNGRepresentation(small));UIImage *compatible=[UIImage imageWithData:jpeg];
    FCheck(jpeg.length && CGImageGetWidth(compatible.CGImage)==12 && CGImageGetHeight(compatible.CGImage)==7,@"photo format fallback retains full pixel dimensions");
    FCheck(!DARPhotoCompatibleJPEG([@"invalid" dataUsingEncoding:NSUTF8StringEncoding]),@"invalid image data never produces a fake saved photo");
    model.albumImages=@[image,image];model.currentImageIndex=2;
    AWELongPressPanelViewGroupModel *nativeGroup=[AWELongPressPanelViewGroupModel new];nativeGroup.groupArr=@[];
    NSArray *original=@[nativeGroup];
    FCheck([DARAugmentLongPressGroups(original,model,YES) isEqual:original],@"disabled media switches leave native menu intact");
    DARSetOption(DAROptionAudioLibrary,YES);DARSetOption(DAROptionImages,YES);
    NSArray *augmented=DARAugmentLongPressGroups(original,model,YES);
    AWELongPressPanelViewGroupModel *custom=augmented.firstObject;
    FCheck(augmented.count==2 && custom.groupArr.count==4 && custom.isModern,@"modern menu contains audio import library current image and full album actions");
    FCheck(original.count==1 && nativeGroup.groupArr.count==0,@"native menu model is never mutated");
    FCheck(DARAugmentLongPressGroups(augmented,model,YES).count==2,@"repeated menu reads cannot duplicate plugin groups");
    AWELongPressPanelTableViewController *classic=[AWELongPressPanelTableViewController new];classic.dataArray=original;classic.awemeModel=model;
    FCheck([(AWELongPressPanelViewGroupModel *)classic.dataArray.firstObject groupType]==0,@"classic menu hook uses native group type");
    AWEModernLongPressPanelTableViewController *modern=[AWEModernLongPressPanelTableViewController new];modern.dataArray=original;modern.awemeModel=model;
    FCheck([(AWELongPressPanelViewGroupModel *)modern.dataArray.firstObject groupArr].count==4,@"modern getter hook injects feature actions");
}
static NSURL *AudioFixtureSeconds(NSURL *directory,NSTimeInterval duration) {
    NSURL *url=[directory URLByAppendingPathComponent:@"fixture.wav"];
    AVAudioFormat *format=[[AVAudioFormat alloc] initStandardFormatWithSampleRate:44100 channels:1];
    NSError *error;AVAudioFile *file=[[AVAudioFile alloc] initForWriting:url settings:format.settings error:&error];
    AVAudioPCMBuffer *buffer=[[AVAudioPCMBuffer alloc] initWithPCMFormat:format frameCapacity:(AVAudioFrameCount)(duration*44100)];buffer.frameLength=buffer.frameCapacity;
    for(AVAudioFrameCount i=0;i<buffer.frameLength;i++)buffer.floatChannelData[0][i]=0.1f*sinf(2.0f*(float)M_PI*440.0f*(float)i/44100.0f);
    BOOL wrote=[file writeFromBuffer:buffer error:&error];
    FCheck(file && wrote && !error,@"audio fixture encodes without microphone or network access");return url;
}
static NSURL *AudioFixture(NSURL *directory) { return AudioFixtureSeconds(directory,2); }
static void TestManualAudioDuration(void(^completion)(void)) {
    DARSetOption(DAROptionCommentAudio,YES);DARSetOption(DAROptionManualAudioDuration,YES);
    NSURL *directory=[[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
    [NSFileManager.defaultManager createDirectoryAtURL:directory withIntermediateDirectories:YES attributes:nil error:NULL];
    NSURL *source=AudioFixtureSeconds(directory,32);
    NSData *sourceBytes=[NSData dataWithContentsOfURL:source];
    NSURL *file=[DARAudioLibrary.shared importFile:source name:@"full32.wav" error:NULL];
    NSURL *recording=[directory URLByAppendingPathComponent:@"manual.m4a"];
    [DARAudioLibrary.shared prepareFile:file completion:^(NSError *error){
        FCheck(!error && DARAudioLibrary.shared.preparedDuration>31.9,@"audio longer than 29.5 seconds is prepared without truncation");
        [sourceBytes writeToURL:recording atomically:YES];
        FeatureRecorder *recorder=[FeatureRecorder new];recorder.url=recording;recorder.currentTime=1.25;
        AWECommentAudioRecorderController *controller=[AWECommentAudioRecorderController new];
        [controller audioRecorderDidFinishRecording:recorder success:YES error:nil];
        NSTimeInterval actual=CMTimeGetSeconds([AVURLAsset URLAssetWithURL:recording options:nil].duration);
        FCheck(controller.calls==1 && fabs(controller.observedDuration-1.25)<0.001 && actual>31.9 && actual<32.1,@"manual release duration is preserved while the outgoing audio file keeps its full length");
        FCheck([[NSData dataWithContentsOfURL:source] isEqual:sourceBytes],@"preparation never modifies the source audio file");
        [DARAudioLibrary.shared prepareFile:file completion:^(NSError *modernError){
            FCheck(!modernError,@"full audio can be prepared for the modern uploader");
            [sourceBytes writeToURL:recording atomically:YES];
            FeatureAudioInput *input=[FeatureAudioInput new];input.audioFilePath=recording.path;input.duration=2500;input.currentTime=2.5;
            id manager=[[NSClassFromString(@"_TtC31AWECommentMediaManagerSwiftImpl27CommentMediaUploaderManager") alloc] init];
            ((id(*)(id,SEL,id))objc_msgSend)(manager,NSSelectorFromString(@"audioUploader:"),input);
            FCheck(input.duration==2500 && input.currentTime==2.5 && CMTimeGetSeconds([AVURLAsset URLAssetWithURL:recording options:nil].duration)>31.9,@"modern upload retains native manual duration fields and the complete audio file");
            [DARAudioLibrary.shared prepareFile:file maxDuration:29.5 completion:^(NSError *clipError){
                FCheck(!clipError && DARAudioLibrary.shared.preparedUsesFileDuration && fabs(DARAudioLibrary.shared.preparedDuration-29.5)<0.1,@"compatibility preparation caps the actual 32-second asset and uses measured output duration");
                [sourceBytes writeToURL:recording atomically:YES];
                recorder.currentTime=1.25;
                [controller audioRecorderDidFinishRecording:recorder success:YES error:nil];
                NSTimeInterval clipped=CMTimeGetSeconds([AVURLAsset URLAssetWithURL:recording options:nil].duration);
                FCheck(fabs(clipped-29.5)<0.1 && fabs(controller.observedDuration-clipped)<0.01 && !DARAudioLibrary.shared.preparedUsesFileDuration,@"compatibility send uses the clipped duration even when manual duration is enabled and clears one-shot state");
                FCheck([[NSData dataWithContentsOfURL:source] isEqual:sourceBytes] && CMTimeGetSeconds([AVURLAsset URLAssetWithURL:file options:nil].duration)>31.9,@"compatibility trimming preserves both original and imported full-length audio");
                [DARAudioLibrary.shared prepareFile:file maxDuration:0 useFileDuration:YES completion:^(NSError *ttsError){
                    FCheck(!ttsError && DARAudioLibrary.shared.preparedUsesFileDuration && DARAudioLibrary.shared.preparedDuration>31.9,@"explicit file-duration preparation keeps the full audio and its measured duration");
                    [sourceBytes writeToURL:recording atomically:YES];
                    recorder.currentTime=1.25;
                    [controller audioRecorderDidFinishRecording:recorder success:YES error:nil];
                    FCheck(controller.observedDuration>31.9,@"file-duration preparation overrides the manual duration field for generated speech");
                    [DARAudioLibrary.shared removeFile:file error:NULL];[NSFileManager.defaultManager removeItemAtURL:directory error:NULL];
                    DARSetOption(DAROptionCommentAudio,NO);completion();
                }];
            }];
        }];
    }];
}
static void WaitForAudioRow(UITableViewController *controller, NSUInteger remaining, void(^completion)(NSError *)) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,50*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        if(DARAudioLibrary.shared.armed && !DARGet(controller,@"preparingFile")) {
            FCheck(controller.navigationItem.prompt==nil,@"row preparation clears its busy prompt");
            completion(nil);return;
        }
        if(!remaining){FCheck(NO,@"inline Send prepares audio within the simulator deadline");return;}
        WaitForAudioRow(controller,remaining-1,completion);
    });
}
static void TestAudioAssistantFolders(NSURL *fixture) {
    DARAudioLibrary *library=DARAudioLibrary.shared;NSError *error;
    NSURL *folder=[library createFolder:NSUUID.UUID.UUIDString inDirectory:library.directory error:&error];
    FCheck(folder && !error && [[library itemsInDirectory:library.directory] containsObject:folder],@"audio assistant creates visible folders in the existing library");
    NSURL *nested=[library importFile:fixture name:@"nested.wav" intoDirectory:folder error:&error];
    FCheck(nested && [[library itemsInDirectory:folder] containsObject:nested],@"audio import targets the selected folder");
    NSURL *renamed=[library renameItem:nested name:@"renamed" error:&error];
    FCheck(renamed && [renamed.lastPathComponent isEqual:@"renamed.wav"] && [NSFileManager.defaultManager fileExistsAtPath:renamed.path],@"rename preserves the actual audio extension");
    FCheck(![library createFolder:@"../escape" inDirectory:folder error:NULL] && ![library createFolder:@"Prepared" inDirectory:library.directory error:NULL],@"folder creation rejects traversal and reserved preparation names");
    NSURL *outside=[[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
    [NSFileManager.defaultManager createDirectoryAtURL:outside withIntermediateDirectories:YES attributes:nil error:NULL];
    NSURL *link=[folder URLByAppendingPathComponent:@"outside-link"];
    [NSFileManager.defaultManager createSymbolicLinkAtURL:link withDestinationURL:outside error:NULL];
    FCheck(![[library itemsInDirectory:folder] containsObject:link] && ![library importFile:fixture name:@"escape.wav" intoDirectory:link error:NULL],@"audio assistant refuses folders resolving outside its library");
    UITableViewController *controller=[[NSClassFromString(@"DARLibraryController") alloc] init];
    DARPut(controller,@"setCurrentDirectory:",folder);[controller loadViewIfNeeded];
    FCheck([controller.title isEqual:folder.lastPathComponent] && [DARGet(controller,@"files") containsObject:renamed],@"nested audio assistant lists its own folder");
    UISearchBar *search=DARGet(controller,@"searchBar");search.text=@"no-such-audio";
    [(id<UISearchBarDelegate>)controller searchBar:search textDidChange:search.text];
    FCheck([DARGet(controller,@"files") count]==0,@"audio search filters the displayed folder");
    search.text=@"renamed";[(id<UISearchBarDelegate>)controller searchBar:search textDidChange:search.text];
    FCheck([DARGet(controller,@"files") containsObject:renamed],@"audio search finds the renamed file");
    UISwipeActionsConfiguration *actions=[controller tableView:controller.tableView trailingSwipeActionsConfigurationForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
    FCheck(actions.actions.count==3 && !actions.performsFirstActionWithFullSwipe,@"audio rows expose delete rename and share without destructive full-swipe");
    [controller setEditing:YES animated:NO];FCheck(controller.tableView.allowsMultipleSelectionDuringEditing && !search.userInteractionEnabled,@"batch selection keeps list filtering stable");
    FCheck(![library renameItem:renamed name:@"../escape" error:NULL],@"audio rename refuses path traversal");
    FCheck([library removeFile:folder error:&error] && ![NSFileManager.defaultManager fileExistsAtPath:renamed.path],@"folder deletion removes its audio contents");
    [NSFileManager.defaultManager removeItemAtURL:outside error:NULL];
}
static void TestAudioRowControls(NSURL *imported, NSURL *fixture, void(^completion)(NSError *)) {
    UITableViewController *controller=[[NSClassFromString(@"DARLibraryController") alloc] init];
    [controller loadViewIfNeeded];
    DARPut(controller,@"setFiles:",@[imported]);
    DARPut(controller,@"setDurations:",@{imported.path:@2});
    NSIndexPath *index=[NSIndexPath indexPathForRow:0 inSection:0];
    UITableViewCell *cell=[controller.tableView.dataSource tableView:controller.tableView cellForRowAtIndexPath:index];
    cell.frame=CGRectMake(0,0,320,64);[cell layoutIfNeeded];
    FCheck([cell.accessoryView isKindOfClass:UIStackView.class],@"each audio row exposes inline controls");
    NSArray *buttons=((UIStackView *)cell.accessoryView).arrangedSubviews;
    FCheck(buttons.count==2,@"audio row contains preview and Send buttons");
    UIButton *play=buttons[0],*send=buttons[1];
    FCheck([play.accessibilityIdentifier isEqual:@"DAR.audio.play"] && [send.accessibilityIdentifier isEqual:@"DAR.audio.send"] && [send.configuration.title isEqual:@"发送"],@"inline controls have accessible preview and Send labels");
    FCheck(CGRectGetMaxX(cell.textLabel.frame)<=CGRectGetMinX(cell.accessoryView.frame),@"audio filename does not overlap inline controls at narrow width");
    [play sendActionsForControlEvents:UIControlEventTouchUpInside];
    FCheck([((AVAudioPlayer *)DARGet(controller,@"player")).url isEqual:imported],@"preview button targets its own audio file");
    NSURL *other=[DARAudioLibrary.shared importFile:fixture name:@"other.wav" error:NULL];
    FCheck(other!=nil,@"second audio fixture imports for row binding regression");
    DARPut(controller,@"setFiles:",@[other,imported]);
    [send sendActionsForControlEvents:UIControlEventTouchUpInside];
    FCheck([DARGet(controller,@"preparingFile") isEqual:imported],@"captured Send button keeps its file after list reordering");
    UITableViewCell *busy=[controller.tableView.dataSource tableView:controller.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:0]];
    UIButton *busySend=((UIStackView *)busy.accessoryView).arrangedSubviews[1];
    FCheck(!busySend.enabled && busySend.configuration.showsActivityIndicator,@"preparing row shows a spinner and prevents duplicate taps");
    UIBarButtonItem *cancel=nil;for(UIBarButtonItem *item in controller.toolbarItems)if([item.title isEqual:@"取消待发送"])cancel=item;
    FCheck(cancel!=nil,@"audio assistant toolbar keeps the cancel-pending action");
    [UIApplication.sharedApplication sendAction:cancel.action to:cancel.target from:cancel forEvent:nil];
    FCheck(!DARGet(controller,@"preparingFile") && !DARAudioLibrary.shared.armed,@"cancel clears row busy and pending audio states");
    [send sendActionsForControlEvents:UIControlEventTouchUpInside];
    FCheck([DARGet(controller,@"preparingFile") isEqual:imported],@"Send can restart immediately after cancellation");
    WaitForAudioRow(controller,1200,^(NSError *error){
        [DARAudioLibrary.shared removeFile:other error:NULL];completion(error);
    });
}
static void TestTextToSpeech(void) {
    NSError *error;
    NSURLRequest *request=DARFishTTSRequest(@" 你好，我是奶绿 ",@"test-key",DARDefaultFishVoiceID,&error);
    FCheck(request && !error && [request.URL.absoluteString isEqual:@"https://api.fish.audio/v1/tts"] && [request.HTTPMethod isEqual:@"POST"],@"Fish TTS request targets the documented endpoint");
    FCheck([[request valueForHTTPHeaderField:@"Authorization"] isEqual:@"Bearer test-key"] && [[request valueForHTTPHeaderField:@"model"] isEqual:@"s3-pro-free"] && [[request valueForHTTPHeaderField:@"Content-Type"] isEqual:@"application/json"],@"Fish TTS request carries the user key and free engine header");
    NSDictionary *body=[NSJSONSerialization JSONObjectWithData:request.HTTPBody options:0 error:NULL];
    FCheck([body[@"text"] isEqual:@"你好，我是奶绿"] && [body[@"reference_id"] isEqual:DARDefaultFishVoiceID] && [body[@"format"] isEqual:@"mp3"] && [body[@"language"] isEqual:@"zh-CN"],@"Fish TTS body selects the 明前奶绿 voice model as MP3");
    FCheck(!DARFishTTSRequest(@"  ",@"test-key",DARDefaultFishVoiceID,&error) && error,@"empty TTS text is rejected before any request");
    NSString *longText=[@"" stringByPaddingToLength:DARTextToSpeechMaxCharacters+1 withString:@"好" startingAtIndex:0];
    FCheck(!DARFishTTSRequest(longText,@"test-key",DARDefaultFishVoiceID,&error) && error,@"over-length TTS text is rejected instead of silently truncated");
    FCheck(!DARFishTTSRequest(@"你好",@" ",DARDefaultFishVoiceID,&error) && error,@"missing Fish API key is rejected before any request");
    FCheck(!DARFishTTSRequest(@"你好",@"test-key",@"bad voice!",&error) && error,@"invalid voice model ID is rejected before any request");
    FCheck([DARFishTTSErrorForStatus(401).localizedDescription containsString:@"API Key"] && [DARFishTTSErrorForStatus(402).localizedDescription containsString:@"免费额度"] && [DARFishTTSErrorForStatus(429).localizedDescription containsString:@"太频繁"],@"Fish TTS failures map to actionable Chinese messages");
    DARSetFishVoiceID(nil);
    FCheck([DARFishVoiceID() isEqual:DARDefaultFishVoiceID],@"voice model defaults to 明前奶绿");
    FCheck(DARSetFishVoiceID(@"custom-voice_1") && [DARFishVoiceID() isEqual:@"custom-voice_1"],@"custom voice model ID persists");
    FCheck(!DARSetFishVoiceID(@"bad voice!") && [DARFishVoiceID() isEqual:@"custom-voice_1"],@"invalid voice model ID does not replace the saved one");
    DARSetFishVoiceID(nil);
    FCheck([DARFishVoiceID() isEqual:DARDefaultFishVoiceID],@"voice model resets to 明前奶绿");
    DARSetFishAPIKey(nil);
    FCheck(DARFishAPIKey()==nil,@"Fish API key starts unset");
    FCheck(DARSetFishAPIKey(@" test-key ") && [DARFishAPIKey() isEqual:@"test-key"],@"Fish API key round-trips through local storage trimmed");
    DARSetFishAPIKey(nil);
    FCheck(DARFishAPIKey()==nil,@"Fish API key clears from local storage");
    UIViewController *tts=[[NSClassFromString(@"DARTtsController") alloc] init];
    [tts loadViewIfNeeded];
    UITextView *textView=DARGet(tts,@"textView");
    UIButton *generate=DARGet(tts,@"generateButton");
    UIButton *prepare=DARGet(tts,@"prepareButton");
    UIButton *prepareIM=DARGet(tts,@"prepareIMButton");
    FCheck(textView && generate && prepare && prepareIM && !generate.enabled && !prepare.enabled && !prepareIM.enabled,@"TTS page starts with generation and comment/IM preparation disabled");
    textView.text=@"你好呀";
    [(id<UITextViewDelegate>)tts textViewDidChange:textView];
    FCheck(generate.enabled && !prepare.enabled && !prepareIM.enabled,@"entering text enables generation but not comment/IM preparation before audio exists");
}
static void RunFeatureTestsWithEntry(void(^completion)(void)) {
    FCheck(DAROptionEnabled(DAROptionManualAudioDuration),@"manual comment duration is enabled by default");
    DARRunPushBindingTests();
    DARRunNotificationTests();
    TestSettingsIPMenus();
    TestTextToSpeech();
    TestLoginDiagnostics();
    FCheck(FindLoginDiagnosticsButton()==nil,@"login errors do not create an overlay over host controls");
    DARSetOption(DAROptionManualAudioDuration,NO);
    FCheck([DARAudioExtensionForDownload([NSURL URLWithString:@"https://example.test/a.MP3"],nil) isEqual:@"mp3"],@"missing Content-Type falls back to the source audio extension");
    FCheck([DARAudioExtensionForDownload([NSURL URLWithString:@"https://example.test/audio?token=123"],@"audio/mpeg") isEqual:@"mp3"],@"downloaded MP3 retains its format even when the URL has no extension");
    FCheck([DARAudioExtensionForDownload([NSURL URLWithString:@"https://example.test/a.WAV?token=123"],@"application/octet-stream") isEqual:@"wav"],@"audio extension fallback ignores query tokens and normalizes case");
    FCheck([DARAudioExtensionForDownload([NSURL URLWithString:@"https://example.test/a.bin"],@"video/mp4") isEqual:@"mp4"],@"video audio fallback keeps a compatible container extension");
    NSURL *temporary=[[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
    [NSFileManager.defaultManager createDirectoryAtURL:temporary withIntermediateDirectories:YES attributes:nil error:NULL];
    NSURL *fixture=AudioFixture(temporary);NSError *error;
    DARAudioLibrary *library=DARAudioLibrary.shared;
    NSURL *imported=[library importFile:fixture name:@"../声音.wav" error:&error];
    FCheck(imported && !error && [imported.path hasPrefix:[library.directory.path stringByAppendingString:@"/"]],@"audio import stays inside the library and sanitizes file names");
    FCheck([library.files containsObject:imported],@"imported audio is visible in the library");
    TestAudioAssistantFolders(fixture);
    NSURL *invalid=[temporary URLByAppendingPathComponent:@"bad.txt"];[@"not audio" writeToURL:invalid atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    FCheck(![library importFile:invalid name:@"invalid" error:&error],@"invalid audio import is rejected");
    FCheck(![library removeFile:fixture error:&error],@"library delete refuses files outside its directory");
    DARSetOption(DAROptionCommentAudio,YES);
    TestAudioRowControls(imported,fixture,^(NSError *prepareError){
        FCheck(!prepareError && library.armed,@"audio is transcoded and armed only after explicit selection");
        FCheck(library.preparedDuration>1.9 && library.preparedDuration<2.1,@"prepared audio preserves actual duration");
        NSURL *recording=[temporary URLByAppendingPathComponent:@"comment.m4a"];
        // A new recording writes fresh data. copyItem preserves the fixture's old
        // modification time and correctly belongs to the delayed-upload case.
        NSData *before=[NSData dataWithContentsOfURL:fixture];
        [before writeToURL:recording atomically:YES];
        FeatureRecorder *recorder=[FeatureRecorder new];recorder.url=recording;recorder.currentTime=1;
        AWECommentAudioRecorderController *controller=[AWECommentAudioRecorderController new];
        [controller audioRecorderDidFinishRecording:recorder success:YES error:nil];
        FCheck(controller.calls==1 && ![controller.observedData isEqual:before],@"comment finish callback receives prepared audio before original processing");
        FCheck(controller.observedDuration>1.9,@"comment recorder duration is updated before original callback");
        FCheck(!library.armed,@"replacement consumes the pending audio once");
        [before writeToURL:recording atomically:YES];
        [controller audioRecorderDidFinishRecording:recorder success:YES error:nil];
        FCheck([controller.observedData isEqual:before],@"next ordinary recording stays unchanged after one-shot consumption");
        [library prepareFile:imported completion:^(NSError *secondError){
            FCheck(!secondError,@"audio can be rearmed for another explicit send");
            [controller audioRecorderDidFinishRecording:recorder success:NO error:nil];
            FCheck(library.armed,@"failed or cancelled recording does not consume pending audio");
            recorder.hasCancelled=YES;
            [controller audioRecorderDidFinishRecording:recorder success:YES error:nil];
            FCheck(library.armed,@"explicit recorder cancellation preserves pending audio even if success is true");
            recorder.hasCancelled=NO;
            AWECommentAudioUploadManager *uploader=[AWECommentAudioUploadManager new];
            [uploader startUploadAudioWithFilePath:recording.path];
            FCheck(library.armed && [uploader.observedData isEqual:before],@"an old delayed upload cannot consume a newly armed selection");
            [before writeToURL:recording atomically:YES];
            [uploader startUploadAudioWithFilePath:recording.path];
            FCheck(uploader.calls==2 && ![uploader.observedData isEqual:before] && !library.armed,@"comment-specific upload fallback replaces and consumes once");
            [library prepareFile:imported completion:^(NSError *modernError){
                FCheck(!modernError,@"modern comment upload can prepare audio");
                [before writeToURL:recording atomically:YES];
                FeatureAudioInput *input=[FeatureAudioInput new];input.audioFilePath=recording.path;
                id manager=[[NSClassFromString(@"_TtC31AWECommentMediaManagerSwiftImpl27CommentMediaUploaderManager") alloc] init];
                id result=((id(*)(id,SEL,id))objc_msgSend)(manager,NSSelectorFromString(@"audioUploader:"),input);
                FCheck(input.currentTime>1.9 && input.currentTime<2.1 && input.duration==(NSInteger)floor(input.currentTime*1000.0),@"modern comment audio model uses integer milliseconds for duration and seconds for currentTime");
                FCheck(result==input && ModernUploadCalls==1 && ![ModernUploadData isEqual:before] && !library.armed,@"modern comment uploader replaces audio and preserves the native return object");
            DARSetOption(DAROptionIMAudio,YES);
            [library prepareFile:imported maxDuration:0 useFileDuration:YES target:DARPendingTargetIM completion:^(NSError *imError){
                FCheck(!imError && [library armedForTarget:DARPendingTargetIM] && ![library armedForTarget:DARPendingTargetComment],@"IM preparation arms only the IM target");
                [before writeToURL:recording atomically:YES];
                [controller audioRecorderDidFinishRecording:recorder success:YES error:nil];
                FCheck([library armedForTarget:DARPendingTargetIM],@"comment recording does not consume IM pending audio");
                AWEIMAudioRecordController *imController=[AWEIMAudioRecordController new];
                recorder.currentTime=1;
                [imController audioRecorderDidFinishRecording:recorder success:YES action:0 error:nil];
                FCheck(imController.calls==1 && ![imController.observedData isEqual:before] && imController.observedDuration>1.9,@"IM finish callback receives prepared audio with actual duration");
                FCheck(!library.armed,@"IM replacement consumes pending audio once");
                DARSetOption(DAROptionIMAudio,NO);
            [library prepareFile:imported completion:^(NSError *thirdError){
                FCheck(!thirdError && library.armed,@"pending state is observable before switching off");
                DARSetOption(DAROptionCommentAudio,NO);FCheck(!library.armed,@"turning comment audio off cancels pending replacement immediately");
                DARSetOption(DAROptionCommentAudio,YES);
                [library prepareFile:imported completion:^(NSError *cancelledError){
                    FCheck(cancelledError && !library.armed,@"disabling during transcoding cannot rearm audio later");
                    [library removeFile:imported error:NULL];[NSFileManager.defaultManager removeItemAtURL:temporary error:NULL];
                    for(NSString *key in @[DAROptionIP,DAROptionAudioLibrary,DAROptionCommentAudio,DAROptionImages])DARSetOption(key,NO);
                    TestManualAudioDuration(^{TestImageSavePipeline(^{FCheck(FindLoginDiagnosticsButton()==nil,@"diagnostic overlay stays absent throughout app interactions");completion();});});
                }];
                DARSetOption(DAROptionCommentAudio,NO);
            }];
            }];
            }];
        }];
    });
}
void DARRunFeatureTests(void(^completion)(void)) {
    DARStartLoginDiagnostics(YES);
    dispatch_async(dispatch_get_main_queue(),^{
        FCheck(FindLoginDiagnosticsButton()==nil,@"startup diagnostics do not create a floating button");
        [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:UIApplication.sharedApplication];
        FCheck(FindLoginDiagnosticsButton()==nil,@"foreground activation keeps diagnostics inside settings");
        RunFeatureTestsWithEntry(completion);
    });
}
#pragma clang diagnostic pop
