#import "DARTts.h"
#import "DARAudio.h"
#import "DARFeatures.h"
#import "DAROptions.h"
#import "DARRuntime.h"
#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <Security/Security.h>
#import <UIKit/UIKit.h>
#include <math.h>

NSString *const DARDefaultFishVoiceID = @"43f26437ff494b4fa93f32bea1480d12";
NSUInteger const DARTextToSpeechMaxCharacters = 120;
static NSString *const DARFishVoiceIDDefaultsKey = @"DAR.tts.voiceID";
static NSString *const DARFishKeychainService = @"local.douyin.antirecall.fish-audio";
static NSString *const DARFishKeychainAccount = @"api-key";

static NSError *DARTtsError(NSString *message) {
    return [NSError errorWithDomain:@"DouyinTextToSpeech" code:1 userInfo:@{NSLocalizedDescriptionKey:message}];
}
static NSString *DARTrimmed(NSString *value) {
    return [value isKindOfClass:NSString.class] ? [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] : @"";
}

// The Keychain is the primary store. Some signing setups give the host app no
// usable keychain access group (the simulator test app is one), so fall back
// to a complete-protection file inside the host app's own sandbox rather than
// losing the key or storing it in plain defaults.
static NSURL *DARFishKeyFileURL(void) {
    NSURL *support = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    return [[support URLByAppendingPathComponent:@"DouyinAntiRecall" isDirectory:YES]
            URLByAppendingPathComponent:@"fish-api-key"];
}
NSString *DARFishAPIKey(void) {
    NSDictionary *query = @{(__bridge id)kSecClass:(__bridge id)kSecClassGenericPassword,
                            (__bridge id)kSecAttrService:DARFishKeychainService,
                            (__bridge id)kSecAttrAccount:DARFishKeychainAccount,
                            (__bridge id)kSecReturnData:@YES,
                            (__bridge id)kSecMatchLimit:(__bridge id)kSecMatchLimitOne};
    CFTypeRef result = NULL;
    OSStatus status = SecItemCopyMatching((__bridge CFDictionaryRef)query, &result);
    if (status == errSecSuccess && result) {
        NSData *data = CFBridgingRelease(result);
        if ([data isKindOfClass:NSData.class] && data.length) {
            NSString *key = DARTrimmed([[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]);
            if (key.length) return key;
        }
    }
    NSString *stored = [NSString stringWithContentsOfURL:DARFishKeyFileURL() encoding:NSUTF8StringEncoding error:NULL];
    NSString *key = DARTrimmed(stored);
    return key.length ? key : nil;
}
BOOL DARSetFishAPIKey(NSString *key) {
    NSString *trimmed = DARTrimmed(key);
    NSDictionary *identity = @{(__bridge id)kSecClass:(__bridge id)kSecClassGenericPassword,
                               (__bridge id)kSecAttrService:DARFishKeychainService,
                               (__bridge id)kSecAttrAccount:DARFishKeychainAccount};
    SecItemDelete((__bridge CFDictionaryRef)identity);
    NSURL *file = DARFishKeyFileURL();
    [NSFileManager.defaultManager removeItemAtURL:file error:NULL];
    if (!trimmed.length) return YES;
    NSMutableDictionary *item = [identity mutableCopy];
    item[(__bridge id)kSecValueData] = [trimmed dataUsingEncoding:NSUTF8StringEncoding];
    item[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
    if (SecItemAdd((__bridge CFDictionaryRef)item, NULL) == errSecSuccess) return YES;
    [NSFileManager.defaultManager createDirectoryAtURL:file.URLByDeletingLastPathComponent
                           withIntermediateDirectories:YES attributes:nil error:NULL];
    NSData *data = [trimmed dataUsingEncoding:NSUTF8StringEncoding];
    if (![data writeToURL:file options:NSDataWritingAtomic | NSDataWritingFileProtectionComplete error:NULL]) return NO;
    [NSFileManager.defaultManager setAttributes:@{NSFilePosixPermissions:@0600} ofItemAtPath:file.path error:NULL];
    return YES;
}
BOOL DARFishVoiceIDIsValid(NSString *voiceID) {
    NSString *trimmed = DARTrimmed(voiceID);
    if (!trimmed.length || trimmed.length > 64) return NO;
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_"];
    return [trimmed rangeOfCharacterFromSet:allowed.invertedSet].location == NSNotFound;
}
NSString *DARFishVoiceID(void) {
    NSString *stored = [NSUserDefaults.standardUserDefaults stringForKey:DARFishVoiceIDDefaultsKey];
    return DARFishVoiceIDIsValid(stored) ? DARTrimmed(stored) : DARDefaultFishVoiceID;
}
BOOL DARSetFishVoiceID(NSString *voiceID) {
    NSString *trimmed = DARTrimmed(voiceID);
    if (!trimmed.length || [trimmed isEqual:DARDefaultFishVoiceID]) {
        [NSUserDefaults.standardUserDefaults removeObjectForKey:DARFishVoiceIDDefaultsKey];
        return YES;
    }
    if (!DARFishVoiceIDIsValid(trimmed)) return NO;
    [NSUserDefaults.standardUserDefaults setObject:trimmed forKey:DARFishVoiceIDDefaultsKey];
    return YES;
}

NSURLRequest *DARFishTTSRequest(NSString *text, NSString *apiKey, NSString *voiceID, NSError **error) {
    NSString *trimmedText = DARTrimmed(text);
    NSString *trimmedKey = DARTrimmed(apiKey);
    NSString *trimmedVoice = DARTrimmed(voiceID);
    if (!trimmedText.length) { if (error) *error = DARTtsError(@"请输入要转成语音的文字"); return nil; }
    if (trimmedText.length > DARTextToSpeechMaxCharacters) {
        if (error) *error = DARTtsError([NSString stringWithFormat:@"文字太长，请控制在 %lu 字以内分段发送", (unsigned long)DARTextToSpeechMaxCharacters]);
        return nil;
    }
    if (!trimmedKey.length) { if (error) *error = DARTtsError(@"请先填写 Fish Audio API Key"); return nil; }
    if (!DARFishVoiceIDIsValid(trimmedVoice)) { if (error) *error = DARTtsError(@"音色模型 ID 无效"); return nil; }
    NSDictionary *body = @{@"text":trimmedText, @"reference_id":trimmedVoice, @"format":@"mp3", @"language":@"zh-CN"};
    NSData *json = [NSJSONSerialization dataWithJSONObject:body options:0 error:error];
    if (!json) return nil;
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://api.fish.audio/v1/tts"]];
    request.HTTPMethod = @"POST";
    request.timeoutInterval = 30;
    request.HTTPBody = json;
    [request setValue:[@"Bearer " stringByAppendingString:trimmedKey] forHTTPHeaderField:@"Authorization"];
    [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    // s3-pro-free is Fish Audio's current free engine; it needs no latency field.
    [request setValue:@"s3-pro-free" forHTTPHeaderField:@"model"];
    return request;
}
NSError *DARFishTTSErrorForStatus(NSInteger status) {
    NSString *message;
    switch (status) {
        case 400: message = @"Fish Audio 拒绝了这次请求，请检查文字和音色模型 ID"; break;
        case 401: case 403: message = @"Fish Audio API Key 无效或没有权限，请重新填写"; break;
        case 402: message = @"Fish Audio 免费额度已结束或余额不足，请到 fish.audio 查看账户"; break;
        case 404: message = @"没有找到这个音色模型，请检查音色模型 ID"; break;
        case 429: message = @"Fish Audio 请求太频繁，请稍后再试"; break;
        default:
            message = status >= 500 ? @"Fish Audio 服务暂时不可用，请稍后再试"
                                    : [NSString stringWithFormat:@"Fish Audio 请求失败（HTTP %ld）", (long)status];
            break;
    }
    return [NSError errorWithDomain:@"DouyinTextToSpeech" code:status userInfo:@{NSLocalizedDescriptionKey:message}];
}

NSURLSessionDataTask *DARGenerateFishSpeech(NSString *text, void (^completion)(NSURL *file, NSError *error)) {
    NSError *requestError;
    NSURLRequest *request = DARFishTTSRequest(text, DARFishAPIKey(), DARFishVoiceID(), &requestError);
    if (!request) {
        dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, requestError); });
        return nil;
    }
    NSString *trimmedText = DARTrimmed(text);
    NSURLSessionDataTask *task = [NSURLSession.sharedSession dataTaskWithRequest:request
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *networkError) {
            NSURL *stored = nil;
            NSError *error = nil;
            if (networkError) {
                error = networkError.code == NSURLErrorCancelled ? DARTtsError(@"已取消生成")
                    : DARTtsError([NSString stringWithFormat:@"网络请求失败，请检查网络后重试（%ld）", (long)networkError.code]);
            } else if (![response isKindOfClass:NSHTTPURLResponse.class]) {
                error = DARTtsError(@"Fish Audio 返回了无法识别的响应");
            } else if (((NSHTTPURLResponse *)response).statusCode != 200) {
                error = DARFishTTSErrorForStatus(((NSHTTPURLResponse *)response).statusCode);
            } else if (data.length < 512 || [response.MIMEType hasPrefix:@"application/json"] || [response.MIMEType hasPrefix:@"text/"]) {
                error = DARTtsError(@"Fish Audio 没有返回有效的音频");
            } else {
                DARAudioLibrary *library = DARAudioLibrary.shared;
                NSURL *folder = [library.directory URLByAppendingPathComponent:@"奶绿语音" isDirectory:YES];
                NSNumber *isFolder;
                [folder getResourceValue:&isFolder forKey:NSURLIsDirectoryKey error:NULL];
                if (!isFolder.boolValue) {
                    NSURL *created = [library createFolder:@"奶绿语音" inDirectory:library.directory error:NULL];
                    folder = created ?: library.directory;
                }
                NSURL *staged = [[NSURL fileURLWithPath:NSTemporaryDirectory()]
                    URLByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"mp3"]];
                if ([data writeToURL:staged options:NSDataWritingAtomic error:&error]) {
                    stored = [library importFile:staged name:trimmedText intoDirectory:folder error:&error];
                    if (stored) error = nil;
                }
                [NSFileManager.defaultManager removeItemAtURL:staged error:NULL];
            }
            dispatch_async(dispatch_get_main_queue(), ^{ completion(stored, error); });
        }];
    [task resume];
    return task;
}

void DARPromptFishAPIKey(UIViewController *presenter, void (^completion)(void)) {
    if (!presenter) presenter = DARTopController();
    if (!presenter) return;
    BOOL hasKey = DARFishAPIKey().length > 0;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Fish Audio API Key"
        message:@"在 fish.audio 登录后，进入开发者页面创建 API Key，再粘贴到这里。Key 只保存在本机（优先 Keychain），只会发送给 api.fish.audio，不会写入仓库或聊天记录。"
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = hasKey ? @"已保存，输入新 Key 可替换" : @"粘贴 API Key";
        field.secureTextEntry = YES;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        NSString *key = DARTrimmed(alert.textFields.firstObject.text);
        if (!key.length) { DARToast(@"没有输入 API Key"); return; }
        DARToast(DARSetFishAPIKey(key) ? @"API Key 已保存到本机" : @"API Key 保存失败，请重试");
        if (completion) completion();
    }]];
    if (hasKey) [alert addAction:[UIAlertAction actionWithTitle:@"清除已保存的 Key" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
        DARSetFishAPIKey(nil); DARToast(@"已清除 API Key"); if (completion) completion();
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [presenter presentViewController:alert animated:YES completion:nil];
}
void DARPromptFishVoiceID(UIViewController *presenter, void (^completion)(void)) {
    if (!presenter) presenter = DARTopController();
    if (!presenter) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"音色模型 ID"
        message:@"默认是 Fish Audio「明前奶绿」。也可以换成 Fish Audio 上其他音色的模型 ID（音色页面地址 fish.audio/m/ 后面的那串）。"
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = DARFishVoiceID();
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        DARToast(DARSetFishVoiceID(alert.textFields.firstObject.text) ? @"音色模型已保存" : @"音色模型 ID 无效");
        if (completion) completion();
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"恢复明前奶绿" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        DARSetFishVoiceID(nil); DARToast(@"已恢复明前奶绿"); if (completion) completion();
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [presenter presentViewController:alert animated:YES completion:nil];
}

@interface DARTtsController : UIViewController <UITextViewDelegate, AVAudioPlayerDelegate>
@property(nonatomic,strong) UITextView *textView;
@property(nonatomic,strong) UILabel *countLabel;
@property(nonatomic,strong) UILabel *statusLabel;
@property(nonatomic,strong) UIButton *generateButton;
@property(nonatomic,strong) UIButton *prepareButton;
@property(nonatomic,strong) UIButton *prepareIMButton;
@property(nonatomic,strong) NSURL *generatedFile;
@property(nonatomic,strong) NSURLSessionDataTask *task;
@property(nonatomic,strong) AVAudioPlayer *player;
@property(nonatomic) BOOL busy;
@property(nonatomic) DARPendingTarget presetTarget;
@property(nonatomic) BOOL hasPresetTarget;
@property(nonatomic,strong) UIButton *quickButton;
@end
@implementation DARTtsController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"奶绿语音";
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"API Key" style:UIBarButtonItemStylePlain target:self action:@selector(editAPIKey)];

    self.textView = [UITextView new];
    self.textView.font = [UIFont systemFontOfSize:17];
    self.textView.layer.borderWidth = 1;
    self.textView.layer.borderColor = UIColor.separatorColor.CGColor;
    self.textView.layer.cornerRadius = 12;
    self.textView.delegate = self;
    self.textView.accessibilityIdentifier = @"DAR.tts.text";
    self.textView.accessibilityLabel = @"要转成语音的文字";

    self.countLabel = [UILabel new];
    self.countLabel.font = [UIFont systemFontOfSize:13];
    self.countLabel.textColor = UIColor.secondaryLabelColor;
    self.countLabel.textAlignment = NSTextAlignmentRight;

    self.generateButton = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *generateStyle = [UIButtonConfiguration borderedProminentButtonConfiguration];
    generateStyle.title = @"生成并试听";
    generateStyle.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    self.generateButton.configuration = generateStyle;
    self.generateButton.accessibilityIdentifier = @"DAR.tts.generate";
    [self.generateButton addTarget:self action:@selector(generate) forControlEvents:UIControlEventTouchUpInside];

    self.quickButton = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *quickStyle = [UIButtonConfiguration filledButtonConfiguration];
    quickStyle.title = self.hasPresetTarget && self.presetTarget == DARPendingTargetIM ? @"一键生成并用于私信" : @"一键生成并用于评论";
    quickStyle.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    self.quickButton.configuration = quickStyle;
    self.quickButton.accessibilityIdentifier = @"DAR.tts.quick";
    [self.quickButton addTarget:self action:@selector(generateAndPrepare) forControlEvents:UIControlEventTouchUpInside];

    self.prepareButton = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *prepareStyle = [UIButtonConfiguration borderedButtonConfiguration];
    prepareStyle.title = @"用于下一条评论语音";
    prepareStyle.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    self.prepareButton.configuration = prepareStyle;
    self.prepareButton.accessibilityIdentifier = @"DAR.tts.prepare";
    [self.prepareButton addTarget:self action:@selector(prepareForComment) forControlEvents:UIControlEventTouchUpInside];

    self.prepareIMButton = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *prepareIMStyle = [UIButtonConfiguration borderedButtonConfiguration];
    prepareIMStyle.title = @"用于下一条私信语音";
    prepareIMStyle.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    self.prepareIMButton.configuration = prepareIMStyle;
    self.prepareIMButton.accessibilityIdentifier = @"DAR.tts.prepareIM";
    [self.prepareIMButton addTarget:self action:@selector(prepareForIM) forControlEvents:UIControlEventTouchUpInside];

    self.statusLabel = [UILabel new];
    self.statusLabel.font = [UIFont systemFontOfSize:14];
    self.statusLabel.textColor = UIColor.secondaryLabelColor;
    self.statusLabel.numberOfLines = 0;
    self.statusLabel.text = DARFishAPIKey().length
        ? @"输入文字后生成，试听满意再用于下一条评论或私信语音。生成音频会存进音频库的「奶绿语音」文件夹。"
        : @"还没有填写 Fish Audio API Key，点右上角「API Key」填写后就能生成。";

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[self.textView, self.countLabel, self.quickButton, self.generateButton, self.prepareButton, self.prepareIMButton, self.statusLabel]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 14;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:stack];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:safe.topAnchor constant:16],
        [stack.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [stack.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
        [self.textView.heightAnchor constraintEqualToConstant:150],
        [self.quickButton.heightAnchor constraintEqualToConstant:52],
        [self.generateButton.heightAnchor constraintEqualToConstant:44],
        [self.prepareButton.heightAnchor constraintEqualToConstant:50],
        [self.prepareIMButton.heightAnchor constraintEqualToConstant:50],
    ]];
    [self updateControls];
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.player stop];
    if (self.isMovingFromParentViewController || self.isBeingDismissed) [self.task cancel];
}
- (void)dismissSelf { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)editAPIKey {
    __weak typeof(self) weakSelf = self;
    DARPromptFishAPIKey(self, ^{ [weakSelf updateControls]; });
}
- (void)textViewDidChange:(__unused UITextView *)textView { [self updateControls]; }
- (void)updateControls {
    NSUInteger length = DARTrimmed(self.textView.text).length;
    self.countLabel.text = [NSString stringWithFormat:@"%lu / %lu 字", (unsigned long)length, (unsigned long)DARTextToSpeechMaxCharacters];
    self.countLabel.textColor = length > DARTextToSpeechMaxCharacters ? UIColor.systemRedColor : UIColor.secondaryLabelColor;
    self.generateButton.enabled = !self.busy && length > 0 && length <= DARTextToSpeechMaxCharacters;
    self.quickButton.enabled = self.generateButton.enabled || (!self.busy && self.generatedFile != nil);
    self.prepareButton.enabled = !self.busy && self.generatedFile != nil;
    self.prepareIMButton.enabled = !self.busy && self.generatedFile != nil;
    UIButtonConfiguration *style = self.generateButton.configuration;
    style.showsActivityIndicator = self.busy;
    self.generateButton.configuration = style;
}
- (void)generate { [self generateWithCompletion:nil]; }
- (void)generateAndPrepare {
    DARPendingTarget target = self.hasPresetTarget ? self.presetTarget : DARPendingTargetComment;
    if (self.generatedFile) { [self prepareForTarget:target]; return; }
    [self generateWithCompletion:^{ [self prepareForTarget:target]; }];
}
- (void)generateWithCompletion:(void (^)(void))completion {
    if (self.busy) return;
    if (!DARFishAPIKey().length) { [self editAPIKey]; return; }
    [self.player stop];
    self.busy = YES;
    self.statusLabel.text = @"正在用明前奶绿生成语音…";
    [self updateControls];
    __weak typeof(self) weakSelf = self;
    self.task = DARGenerateFishSpeech(self.textView.text, ^(NSURL *file, NSError *error) {
        DARTtsController *strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.busy = NO;
        strongSelf.task = nil;
        if (error || !file) {
            strongSelf.statusLabel.text = error.localizedDescription ?: @"生成失败，请重试";
            [strongSelf updateControls];
            return;
        }
        strongSelf.generatedFile = file;
        NSTimeInterval duration = CMTimeGetSeconds([AVURLAsset URLAssetWithURL:file options:nil].duration);
        strongSelf.statusLabel.text = isfinite(duration) && duration > 0
            ? [NSString stringWithFormat:@"已生成（%.1f 秒）并存入音频库。试听满意后点「用于下一条评论语音」或「用于下一条私信语音」。", duration]
            : @"已生成并存入音频库。试听满意后点「用于下一条评论语音」或「用于下一条私信语音」。";
        [strongSelf updateControls];
        if (completion) { completion(); return; }
        NSError *playError;
        strongSelf.player = [[AVAudioPlayer alloc] initWithContentsOfURL:file error:&playError];
        strongSelf.player.delegate = strongSelf;
        if (playError || ![strongSelf.player play]) DARToast(@"生成成功，但试听播放失败");
    });
    if (!self.task) { self.busy = NO; [self updateControls]; }
}
- (void)prepareForComment { [self prepareForTarget:DARPendingTargetComment]; }
- (void)prepareForIM { [self prepareForTarget:DARPendingTargetIM]; }
- (void)prepareForTarget:(DARPendingTarget)target {
    if (self.busy || !self.generatedFile) return;
    [self.player stop];
    BOOL im = target == DARPendingTargetIM;
    NSString *option = im ? DAROptionIMAudio : DAROptionCommentAudio;
    BOOL enabledHere = !DAROptionEnabled(option);
    if (enabledHere) DARSetOption(option, YES);
    NSTimeInterval duration = CMTimeGetSeconds([AVURLAsset URLAssetWithURL:self.generatedFile options:nil].duration);
    NSTimeInterval maxDuration = !im && isfinite(duration) && duration > 29.5 ? 29.5 : 0;
    self.busy = YES;
    self.statusLabel.text = im ? @"正在准备私信语音…" : @"正在准备评论语音…";
    [self updateControls];
    __weak typeof(self) weakSelf = self;
    [DARAudioLibrary.shared prepareFile:self.generatedFile maxDuration:maxDuration useFileDuration:YES target:target completion:^(NSError *error) {
        DARTtsController *strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.busy = NO;
        [strongSelf updateControls];
        if (error) { strongSelf.statusLabel.text = error.localizedDescription; return; }
        NSString *message = im
            ? [NSString stringWithFormat:@"%@返回私信聊天，按住原生语音按钮约 1 秒松开，就会发出这条奶绿语音。仅替换下一次私信语音，5 分钟内有效。",
                enabledHere ? @"已自动开启「私信发送库内音频」。\n" : @""]
            : [NSString stringWithFormat:@"%@返回评论区，按住原生语音按钮约 1 秒松开，就会发出这条奶绿语音。仅替换下一次评论语音，5 分钟内有效。",
                enabledHere ? @"已自动开启「评论区发送库内音频」。\n" : @""];
        strongSelf.statusLabel.text = message;
        UIAlertController *ready = [UIAlertController alertControllerWithTitle:im ? @"私信语音已准备" : @"评论语音已准备" message:message preferredStyle:UIAlertControllerStyleAlert];
        [ready addAction:[UIAlertAction actionWithTitle:@"完成" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
            if (strongSelf.navigationController.presentingViewController) [strongSelf.navigationController dismissViewControllerAnimated:YES completion:nil];
            else [strongSelf.navigationController popToRootViewControllerAnimated:YES];
        }]];
        [strongSelf presentViewController:ready animated:YES completion:nil];
    }];
}
@end

void DAROpenTextToSpeech(UIViewController *presenter) {
    if (!presenter) presenter = DARTopController();
    if (!presenter) return;
    DARTtsController *controller = [DARTtsController new];
    if (presenter.navigationController) {
        [presenter.navigationController pushViewController:controller animated:YES];
    } else {
        UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:controller];
        navigation.modalPresentationStyle = UIModalPresentationPageSheet;
        controller.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:controller action:@selector(dismissSelf)];
        [presenter presentViewController:navigation animated:YES completion:nil];
    }
}

static void DAROpenTextToSpeechForTarget(UIViewController *presenter, DARPendingTarget target) {
    if (!presenter) presenter = DARTopController();
    if (!presenter) return;
    DARTtsController *controller = [DARTtsController new];
    controller.presetTarget = target;
    controller.hasPresetTarget = YES;
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:controller];
    navigation.modalPresentationStyle = UIModalPresentationPageSheet;
    controller.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:controller action:@selector(dismissSelf)];
    [presenter presentViewController:navigation animated:YES completion:nil];
}

@interface DARIMEntryButton : UIButton
@end
@implementation DARIMEntryButton
- (void)darOpen { DAROpenTextToSpeechForTarget(DARTopController(), DARPendingTargetIM); }
@end

static IMP DAROriginalIMConversationAppear;
static void DARIMConversationAppear(UIViewController *self, SEL selector, BOOL animated) {
    ((void (*)(id, SEL, BOOL))DAROriginalIMConversationAppear)(self, selector, animated);
    if ([self.view viewWithTag:0x444152]) { [self.view bringSubviewToFront:[self.view viewWithTag:0x444152]]; return; }
    DARIMEntryButton *button = [DARIMEntryButton buttonWithType:UIButtonTypeSystem];
    button.tag = 0x444152;
    UIButtonConfiguration *style = [UIButtonConfiguration filledButtonConfiguration];
    style.title = @"奶绿";
    style.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    style.baseBackgroundColor = [UIColor colorWithRed:0.55 green:0.78 blue:0.55 alpha:0.95];
    button.configuration = style;
    button.accessibilityIdentifier = @"DAR.im.ttsEntry";
    [button addTarget:button action:@selector(darOpen) forControlEvents:UIControlEventTouchUpInside];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:button];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [button.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-12],
        [button.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-190],
        [button.widthAnchor constraintEqualToConstant:64],
        [button.heightAnchor constraintEqualToConstant:36],
    ]];
}
BOOL DARInstallIMEntryHooks(void) {
    return DARHook(NSClassFromString(@"AWEIMConversationViewController"), @"viewDidAppear:",
                   (IMP)DARIMConversationAppear, &DAROriginalIMConversationAppear, "v", 3);
}
