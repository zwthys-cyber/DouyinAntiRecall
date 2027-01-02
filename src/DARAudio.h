#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>
FOUNDATION_EXPORT NSString *DARAudioExtensionForDownload(NSURL *url, NSString *MIMEType);
FOUNDATION_EXPORT void DARSaveLastPlayedCommentAudio(void (^completion)(NSError *error));
typedef NS_ENUM(NSInteger, DARPendingTarget) { DARPendingTargetComment, DARPendingTargetIM };
@interface DARAudioLibrary : NSObject
+ (instancetype)shared;
- (instancetype)initWithDirectory:(NSURL *)directory;
@property(nonatomic, readonly) NSURL *directory;
@property(nonatomic, readonly) BOOL armed;
@property(nonatomic, readonly) NSTimeInterval preparedDuration;
@property(nonatomic, readonly) BOOL preparedUsesFileDuration;
- (NSArray<NSURL *> *)files;
- (NSArray<NSURL *> *)itemsInDirectory:(NSURL *)directory;
- (NSURL *)createFolder:(NSString *)name inDirectory:(NSURL *)directory error:(NSError **)error;
- (NSURL *)renameItem:(NSURL *)file name:(NSString *)name error:(NSError **)error;
- (NSURL *)importFile:(NSURL *)source name:(NSString *)name intoDirectory:(NSURL *)directory error:(NSError **)error;
- (NSURL *)importFile:(NSURL *)source name:(NSString *)name error:(NSError **)error;
- (void)download:(NSURL *)source name:(NSString *)name completion:(void(^)(NSError *error))completion;
- (BOOL)removeFile:(NSURL *)file error:(NSError **)error;
- (void)prepareFile:(NSURL *)file completion:(void(^)(NSError *error))completion;
- (void)prepareFile:(NSURL *)file maxDuration:(NSTimeInterval)maxDuration completion:(void(^)(NSError *error))completion;
- (void)prepareFile:(NSURL *)file maxDuration:(NSTimeInterval)maxDuration useFileDuration:(BOOL)useFileDuration completion:(void(^)(NSError *error))completion;
- (void)prepareFile:(NSURL *)file maxDuration:(NSTimeInterval)maxDuration useFileDuration:(BOOL)useFileDuration target:(DARPendingTarget)target completion:(void(^)(NSError *error))completion;
- (BOOL)armedForTarget:(DARPendingTarget)target;
- (void)cancelPending;
- (BOOL)replaceCommentRecording:(NSURL *)recording error:(NSError **)error;
- (BOOL)replaceRecording:(NSURL *)recording forTarget:(DARPendingTarget)target error:(NSError **)error;
@end
