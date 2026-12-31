#import <Foundation/Foundation.h>

static inline BOOL DARHostBuildIsSupported(NSBundle *bundle) {
    NSString *version = [bundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    NSString *build = [bundle objectForInfoDictionaryKey:@"CFBundleVersion"];
    return [bundle.bundleIdentifier isEqualToString:@"com.ss.iphone.ugc.Aweme"] &&
        (([version isEqualToString:@"41.6.0"] && [build isEqualToString:@"416027"]) ||
         ([version isEqualToString:@"41.7.0"] && [build isEqualToString:@"417015"]));
}
