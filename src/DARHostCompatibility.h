#import <Foundation/Foundation.h>

static inline BOOL DARHostIdentifierIsSupported(NSString *identifier) {
    if ([identifier isEqualToString:@"com.ss.iphone.ugc.Aweme"]) return YES;
    NSString *prefix = @"com.ss.iphone.ugc.Aweme.";
    if (![identifier hasPrefix:prefix] || identifier.length != prefix.length + 10) return NO;

    NSString *teamIdentifier = [identifier substringFromIndex:prefix.length];
    NSCharacterSet *teamCharacters = [NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"];
    return [teamIdentifier rangeOfCharacterFromSet:teamCharacters.invertedSet].location == NSNotFound;
}

static inline BOOL DARHostBuildIsSupported(NSBundle *bundle) {
    NSString *version = [bundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    NSString *build = [bundle objectForInfoDictionaryKey:@"CFBundleVersion"];
    return DARHostIdentifierIsSupported(bundle.bundleIdentifier) &&
        (([version isEqualToString:@"41.6.0"] && [build isEqualToString:@"416027"]) ||
         ([version isEqualToString:@"41.7.0"] && [build isEqualToString:@"417015"]));
}
