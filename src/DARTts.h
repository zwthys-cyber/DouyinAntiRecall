#import <Foundation/Foundation.h>

// Fish Audio text-to-speech with the 明前奶绿 voice model. The API key is the
// user's own, stored on device (Keychain first), and is only sent to api.fish.audio.
FOUNDATION_EXPORT NSString *const DARDefaultFishVoiceID;
FOUNDATION_EXPORT NSUInteger const DARTextToSpeechMaxCharacters;

FOUNDATION_EXPORT NSString *DARFishAPIKey(void);
FOUNDATION_EXPORT BOOL DARSetFishAPIKey(NSString *key);
FOUNDATION_EXPORT NSString *DARFishVoiceID(void);
FOUNDATION_EXPORT BOOL DARSetFishVoiceID(NSString *voiceID);
FOUNDATION_EXPORT BOOL DARFishVoiceIDIsValid(NSString *voiceID);

// Pure request construction, separated so simulator tests can verify the exact
// endpoint, headers and JSON body without network access or a real key.
FOUNDATION_EXPORT NSURLRequest *DARFishTTSRequest(NSString *text, NSString *apiKey, NSString *voiceID, NSError **error);
FOUNDATION_EXPORT NSError *DARFishTTSErrorForStatus(NSInteger status);

// Generates speech for text, stores the MP3 in the audio library under
// 奶绿语音/, and calls back on the main queue with the stored file. Returns
// the in-flight task so the caller can cancel it, or nil when validation
// fails before any request is made.
FOUNDATION_EXPORT NSURLSessionDataTask *DARGenerateFishSpeech(NSString *text, void (^completion)(NSURL *file, NSError *error));

@class UIViewController;
FOUNDATION_EXPORT void DARPromptFishAPIKey(UIViewController *presenter, void (^completion)(void));
FOUNDATION_EXPORT void DARPromptFishVoiceID(UIViewController *presenter, void (^completion)(void));
