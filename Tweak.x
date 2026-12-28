#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>

@interface LSApplicationWorkspace : NSObject
+ (instancetype)defaultWorkspace;
- (BOOL)openApplicationWithBundleID:(NSString *)bid;
- (BOOL)openSensitiveURL:(NSURL *)url withOptions:(NSDictionary *)opts;
@end

static NSDictionary *Prefs(void) {
    return [NSDictionary dictionaryWithContentsOfFile:@"/var/mobile/Library/Preferences/com.tweak.siriai.plist"];
}

static void Speak(NSString *text) {
    if (!text.length) return;
    static AVSpeechSynthesizer *synth;
    if (!synth) synth = [AVSpeechSynthesizer new];
    AVSpeechUtterance *u = [AVSpeechUtterance speechUtteranceWithString:text];
    u.voice = [AVSpeechSynthesisVoice voiceWithLanguage:@"vi-VN"];
    [synth speakUtterance:u];
}

static void RunAction(NSString *action, NSString *arg) {
    LSApplicationWorkspace *ws = [%c(LSApplicationWorkspace) defaultWorkspace];
    if ([action isEqual:@"open_app"]) {
        [ws openApplicationWithBundleID:arg];
    } else if ([action isEqual:@"open_url"]) {
        NSURL *url = [NSURL URLWithString:arg];
        if (url) [ws openSensitiveURL:url withOptions:nil];
    } else if ([action isEqual:@"brightness"]) {
        [UIScreen mainScreen].brightness = MAX(0, MIN(1, arg.floatValue));
    } else if ([action isEqual:@"torch"]) {
        AVCaptureDevice *d = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
        if (d.hasTorch && [d lockForConfiguration:nil]) {
            d.torchMode = [arg isEqual:@"on"] ? AVCaptureTorchModeOn : AVCaptureTorchModeOff;
            [d unlockForConfiguration];
        }
    }
}

static void AskGemini(NSString *question) {
    NSDictionary *p = Prefs();
    if (p[@"enabled"] && ![p[@"enabled"] boolValue]) return;
    NSString *key = p[@"apiKey"];
    NSString *model = [p[@"model"] length] ? p[@"model"] : @"gemini-flash-latest";
    if (!key.length) { Speak(@"Bạn chưa nhập API key"); return; }

    NSString *sys = @"Bạn là trợ lý trên iPhone iOS 12. Chỉ trả về JSON {\"say\":string,\"action\":string,\"arg\":string}. "
        "action: none, open_app (arg là bundle id, ví dụ ảnh=com.apple.mobileslideshow, camera=com.apple.camera, cài đặt=com.apple.Preferences), "
        "open_url (arg là URL), brightness (0..1), torch (on/off). say là câu trả lời ngắn bằng tiếng Việt.";
    NSDictionary *body = @{
        @"system_instruction": @{@"parts": @[@{@"text": sys}]},
        @"contents": @[@{@"role": @"user", @"parts": @[@{@"text": question}]}],
        @"generationConfig": @{@"responseMimeType": @"application/json"}
    };
    NSString *url = [NSString stringWithFormat:@"https://generativelanguage.googleapis.com/v1beta/models/%@:generateContent", model];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:url]];
    req.HTTPMethod = @"POST";
    req.timeoutInterval = 20;
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [req setValue:key forHTTPHeaderField:@"x-goog-api-key"];
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];

    [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *res, NSError *err) {
        NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSArray *all = [json valueForKeyPath:@"candidates.content.parts"];
        NSArray *parts = all.firstObject;
        NSDictionary *part = [parts isKindOfClass:[NSArray class]] ? parts.firstObject : nil;
        NSString *text = part[@"text"];
        NSDictionary *out = text ? [NSJSONSerialization JSONObjectWithData:[text dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (![out isKindOfClass:[NSDictionary class]]) {
                NSLog(@"[SiriAI] loi: %@ %@", err, json);
                Speak(@"Không gọi được Gemini");
                return;
            }
            Speak([out[@"say"] description]);
            RunAction(out[@"action"], [out[@"arg"] description]);
        });
    }] resume];
}

%hook AFConnectionClientServiceDelegate
- (void)speechRecognized:(id)result {
    %orig;
    @try {
        NSMutableArray *words = [NSMutableArray array];
        for (id phrase in [result valueForKeyPath:@"recognition.phrases"]) {
            id best = [[phrase valueForKey:@"interpretations"] firstObject];
            for (id token in [best valueForKey:@"tokens"]) {
                NSString *t = [token valueForKey:@"text"];
                if (t) [words addObject:t];
            }
        }
        NSLog(@"[SiriAI] nghe: %@", words);
        if (words.count) AskGemini([words componentsJoinedByString:@" "]);
    } @catch (NSException *e) {
        NSLog(@"[SiriAI] %@", e);
    }
}
%end
