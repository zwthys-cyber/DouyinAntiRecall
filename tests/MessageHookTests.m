#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import "DARCache.h"
#import "DARBadge.h"
#import "DAROptions.h"
#import "DARHostCompatibility.h"
extern BOOL DARInstallForTesting(void);

static void Check(BOOL condition, NSString *message) {
    if (!condition) { NSLog(@"FAIL: %@", message); exit(1); }
}
@interface TestStore : NSObject
@property(nonatomic, copy) NSString *userID;
@end
@implementation TestStore
@end
@interface TestModel : NSObject <NSCopying>
@property(nonatomic) long long sender;
@property(nonatomic, copy) NSString *identifier;
@property(nonatomic, copy) NSString *belongingConversationIdentifier;
@property(nonatomic, copy) NSDictionary *extDictionary;
@property(nonatomic, copy) NSDictionary *contentDictionary;
@end
@implementation TestModel
- (id)copyWithZone:(NSZone *)zone {
    TestModel *copy = [[[self class] allocWithZone:zone] init];
    copy.sender = self.sender;
    copy.identifier = self.identifier;
    copy.belongingConversationIdentifier = self.belongingConversationIdentifier;
    copy.extDictionary = self.extDictionary;
    copy.contentDictionary = self.contentDictionary;
    return copy;
}
@end
// Match the target's observed method ABI; simulate the disassembled recall conversion.
@interface TIMXOMessage : NSObject
@property(nonatomic, strong) TestStore *db;
@property(nonatomic, strong) TestModel *lastModel;
@property(nonatomic, strong) NSDictionary *content;
@property(nonatomic) BOOL recalled;
@property(nonatomic) NSUInteger calls;
- (void)applyLogicWithModel_DouYin:(id)model;
- (NSDictionary *)syncedExt;
@end
@implementation TIMXOMessage
- (NSDictionary *)syncedExt { return self.lastModel.extDictionary; }
- (void)applyLogicWithModel_DouYin:(id)model {
    self.calls++;
    self.lastModel = model;
    id flag = [model extDictionary][@"s:is_recalled"];
    self.recalled = [flag respondsToSelector:@selector(boolValue)] && [flag boolValue];
    self.content = self.recalled ? @{} : [model contentDictionary];
}
@end
static TestModel *Model(NSString *identifier, long long sender, NSDictionary *ext, NSDictionary *content) {
    TestModel *m = [TestModel new];
    m.identifier = identifier; m.sender = sender; m.belongingConversationIdentifier = @"conversation-A";
    m.extDictionary = ext; m.contentDictionary = content;
    return m;
}
int main(void) {
    @autoreleasepool {
        Check(DARHostIdentifierIsSupported(@"com.ss.iphone.ugc.Aweme"), @"original host identifier");
        Check(DARHostIdentifierIsSupported(@"com.ss.iphone.ugc.Aweme.ABCDE12345"), @"SideInstaller team suffix");
        Check(!DARHostIdentifierIsSupported(@"com.ss.iphone.ugc.Aweme.ABCDE12345.Share"), @"extension is not the host");
        Check(!DARHostIdentifierIsSupported(@"com.ss.iphone.ugc.Aweme.123"), @"invalid team suffix");
        Check(!DARHostIdentifierIsSupported(@"com.example.other.ABCDE12345"), @"unrelated app is not the host");
        DARSetOption(DAROptionAntiRecall,YES); DARSetOption(DAROptionBadge,YES);
        Check(DARInstallForTesting(), @"hook installs");
        Check(DARInstallForTesting(), @"repeated installation is idempotent");
        TIMXOMessage *message = [TIMXOMessage new];
        message.db = [TestStore new]; message.db.userID = @"1001";
        __block NSUInteger notices = 0;
        __block NSString *noticeKey;
        __block BOOL noticeAfterOriginal = NO;
        id statusObserver = [[NSNotificationCenter defaultCenter]
            addObserverForName:DARRecallStatusDidChangeNotification object:nil queue:nil
            usingBlock:^(NSNotification *notice) {
                notices++;
                noticeKey = notice.userInfo[@"key"];
                noticeAfterOriginal = message.calls > 0 && DARHasRecallBadge(message) && NSThread.isMainThread;
            }];
        NSString *identifier = NSUUID.UUID.UUIDString;
        NSDictionary *body = @{@"text": @"retained text", @"nullable": NSNull.null};
        TestModel *normal = Model(identifier, 2002, @{@"business": @"unchanged"}, body);
        [message applyLogicWithModel_DouYin:normal];
        Check(message.lastModel == normal && !message.recalled, @"normal messages forwarded unchanged");
        Check(notices == 0, @"ordinary updates do not notify badge refresh");
        NSDictionary *recallExt = @{@"s:is_recalled": @"true", @"s:recall_uid": @"2002",
                                     @"s:recall_role": @1, @"business": @"unchanged"};
        TestModel *recall = Model(identifier, 2002, recallExt, @{});
        [message applyLogicWithModel_DouYin:recall];
        Check(notices == 1 && noticeAfterOriginal, @"recall notifies on main after the original model update");
        NSData *expectedData = [NSJSONSerialization dataWithJSONObject:@[@1001, @"conversation-A", identifier] options:0 error:NULL];
        NSString *expectedKey = [[NSString alloc] initWithData:expectedData encoding:NSUTF8StringEncoding];
        Check([noticeKey isEqual:expectedKey], @"refresh notification includes account conversation and message identity");
        NSDictionary *markedBody = body;
        Check(!message.recalled && [message.content isEqual:markedBody], @"incoming recall retains unmodified content");
        Check([normal.contentDictionary isEqual:body], @"badge never mutates the original content");
        [message applyLogicWithModel_DouYin:recall];
        Check([message.content isEqual:markedBody], @"repeated recall never adds text");
        Check(DARHasRecallBadge(message), @"retained messages carry a separate display status");
        Check(message.lastModel != recall && [recall.extDictionary isEqual:recallExt], @"upstream model never mutated");
        Check([message.lastModel.extDictionary[@"business"] isEqual:@"unchanged"], @"unrelated metadata preserved");
        Check(message.calls == 3, @"one original call per update");
        [message applyLogicWithModel_DouYin:Model(NSUUID.UUID.UUIDString, 2002, recallExt, @{@"text": @"present"})];
        Check(!message.recalled && [message.content[@"text"] isEqual:@"present"], @"retains original content without a text marker");
        NSDictionary *placeholder = @{@"text": @"Recall Content Hided"};
        NSString *protectedID = NSUUID.UUID.UUIDString;
        [message applyLogicWithModel_DouYin:Model(protectedID, 2002, @{}, body)];
        TestModel *placeholderUpdate = Model(protectedID, 2002, @{}, placeholder);
        [message applyLogicWithModel_DouYin:placeholderUpdate];
        Check(message.lastModel == placeholderUpdate && [message.content isEqual:placeholder], @"ordinary literal sentinel text is displayed unchanged");
        [message applyLogicWithModel_DouYin:Model(protectedID, 2002, recallExt, placeholder)];
        Check(!message.recalled && [message.content isEqual:body], @"placeholder updates never overwrite a known original snapshot");
        TestModel *unavailable = Model(NSUUID.UUID.UUIDString, 2002, recallExt, placeholder);
        [message applyLogicWithModel_DouYin:unavailable];
        Check(message.lastModel == unavailable && message.recalled && !DARHasRecallBadge(message), @"placeholder-only recall with no original keeps native recall handling");
        NSString *legacyID = NSUUID.UUID.UUIDString;
        NSData *legacyData = [NSJSONSerialization dataWithJSONObject:@[@1001, @"conversation-A", legacyID] options:0 error:NULL];
        NSString *legacyKey = [[NSString alloc] initWithData:legacyData encoding:NSUTF8StringEncoding];
        [[DARCache shared] storeContent:placeholder forKey:legacyKey];
        [message applyLogicWithModel_DouYin:Model(legacyID, 2002, recallExt, @{@"text": @"genuine incoming body"})];
        Check([message.content[@"text"] isEqual:@"genuine incoming body"], @"old placeholder cache does not mask a genuine incoming original");
        [message applyLogicWithModel_DouYin:Model(legacyID, 2002, recallExt, @{})];
        Check([message.content[@"text"] isEqual:@"genuine incoming body"] && !message.recalled, @"original first seen on a recalled model survives subsequent empty updates");
        NSDictionary *quoted = @{@"text": @"the phrase Recall Content Hided is shown"};
        [message applyLogicWithModel_DouYin:Model(NSUUID.UUID.UUIDString, 2002, recallExt, quoted)];
        Check([message.content isEqual:quoted] && !message.recalled, @"sentinel words inside normal text are not treated as a placeholder");
        NSDictionary *mediaWithSentinel = @{@"text": @"Recall Content Hided", @"resource": @{@"uri": @"example"}};
        [message applyLogicWithModel_DouYin:Model(NSUUID.UUID.UUIDString, 2002, recallExt, mediaWithSentinel)];
        Check([message.content isEqual:mediaWithSentinel] && !message.recalled, @"structured media is not discarded based on its text field");
        NSDictionary *mention = @{@"text": @"@friend hello", @"mentions": @[@{@"offset": @0, @"length": @7}]};
        [message applyLogicWithModel_DouYin:Model(NSUUID.UUID.UUIDString, 2002, recallExt, mention)];
        Check([message.content[@"text"] hasPrefix:mention[@"text"]] &&
              [message.content[@"mentions"] isEqual:mention[@"mentions"]], @"original text and mention offsets preserved");
        NSDictionary *media = @{@"resource": @{@"uri": @"example"}, @"text": NSNull.null};
        [message applyLogicWithModel_DouYin:Model(NSUUID.UUID.UUIDString, 2002, recallExt, media)];
        Check(!message.recalled && [message.content isEqual:media], @"media and non-string text payloads stay intact");
        Check(DARHasRecallBadge(message), @"retained media also carries display status");
        [message applyLogicWithModel_DouYin:Model(NSUUID.UUID.UUIDString, 2002, recallExt, @{})];
        Check(message.recalled, @"missing original content leaves recall unchanged");
        [message applyLogicWithModel_DouYin:Model(identifier, 1001, recallExt, body)];
        Check(message.recalled, @"outgoing recalls remain enabled");
        Check(!DARHasRecallBadge(message), @"outgoing messages never carry a recall badge");
        Check([message.lastModel.contentDictionary isEqual:body], @"outgoing recalls never gain the marker");
        NSMutableDictionary *selfRecall = [recallExt mutableCopy]; selfRecall[@"s:recall_uid"] = @"1001";
        [message applyLogicWithModel_DouYin:Model(identifier, 2002, selfRecall, body)];
        Check(message.recalled, @"current account recalling another message remains enabled");
        message.db.userID = @"3003";
        [message applyLogicWithModel_DouYin:recall];
        Check(message.recalled, @"cache does not cross accounts");
        message.db.userID = @"1001";
        recall.belongingConversationIdentifier = @"conversation-B";
        [message applyLogicWithModel_DouYin:recall];
        Check(message.recalled, @"cache does not cross conversations");
        message.db.userID = nil;
        [message applyLogicWithModel_DouYin:Model(identifier, 2002, recallExt, body)];
        Check(message.recalled, @"unknown account fails open");
        message.db.userID = @"1001";
        [message applyLogicWithModel_DouYin:Model(identifier, 0, recallExt, body)];
        Check(message.recalled, @"unknown sender fails open");
        [message applyLogicWithModel_DouYin:Model(identifier, 2002, @{@"s:is_recalled": NSNull.null}, body)];
        Check(!message.recalled, @"malformed flag does not enter recall path");
        Check([message.content isEqual:body], @"ordinary messages remain unmarked");
        Check(!DARHasRecallBadge(message), @"ordinary updates clear the previous display status");
        NSURL *file = [[NSURL fileURLWithPath:NSTemporaryDirectory()]
                       URLByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingString:@".json"]];
        DARCache *cache = [[DARCache alloc] initWithURL:file];
        [cache storeContent:body forKey:@"key"];
        [cache flush];
        DARCache *reloaded = [[DARCache alloc] initWithURL:file];
        Check([[reloaded contentForKey:@"key"] isEqual:body], @"cache survives process restart including JSON null");
        NSString *large = [@"x" stringByPaddingToLength:70000 withString:@"x" startingAtIndex:0];
        [cache storeContent:@{@"text": large} forKey:@"oversize"];
        Check(![cache contentForKey:@"oversize"], @"oversized content rejected");
        for (int i=0; i<1001; i++) [cache storeContent:@{@"text": @(i)} forKey:[NSString stringWithFormat:@"entry-%d",i]];
        Check(![cache contentForKey:@"entry-0"], @"cache evicts oldest entries");
        [[NSFileManager defaultManager] removeItemAtURL:file error:NULL];
        DARSetOption(DAROptionAntiRecall,NO);
        TestModel *disabledRecall=Model(NSUUID.UUID.UUIDString,2002,recallExt,body);
        [message applyLogicWithModel_DouYin:disabledRecall];
        Check(message.lastModel==disabledRecall && message.recalled,@"anti-recall switch restores original handling");
        DARSetOption(DAROptionAntiRecall,YES);
        [message applyLogicWithModel_DouYin:Model(NSUUID.UUID.UUIDString,2002,recallExt,body)];
        DARSetOption(DAROptionBadge,NO);
        Check(!DARHasRecallBadge(message) && !message.recalled,@"badge switch hides status while retention stays enabled");
        DARSetOption(DAROptionBadge,YES);
        Check(DARHasRecallBadge(message),@"badge switch restores retained status");
        [[NSNotificationCenter defaultCenter] removeObserver:statusObserver];
        puts("PASS: message conversion, ownership, isolation, immutability, persistence, cache limits, live status notification");
    }
    return 0;
}
