//
//  RDEPUBDeobfuscator.m
//  ReadiumOC
//

#import "RDEPUBDeobfuscator.h"
#import <CommonCrypto/CommonDigest.h>

NSString *const RDEPUBAlgorithmIDPFObfuscation = @"http://www.idpf.org/2008/embedding";
NSString *const RDEPUBAlgorithmAdobeObfuscation = @"http://ns.adobe.com/pdf/enc#RC";

@implementation RDEPUBDeobfuscator {
    NSString *_identifier;
}

- (instancetype)initWithPublicationIdentifier:(NSString *)publicationIdentifier {
    if ((self = [super init])) {
        _identifier = [publicationIdentifier copy];
    }
    return self;
}

- (NSData *)IDPFKey {
    NSString *trimmed = [[_identifier componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@""];
    NSData *data = [trimmed dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char digest[CC_SHA1_DIGEST_LENGTH];
    CC_SHA1(data.bytes, (CC_LONG)data.length, digest);
    return [NSData dataWithBytes:digest length:CC_SHA1_DIGEST_LENGTH];
}

- (NSData *)adobeKey {
    NSString *hex = [_identifier stringByReplacingOccurrencesOfString:@"urn:uuid:" withString:@""];
    hex = [hex stringByReplacingOccurrencesOfString:@"-" withString:@""];
    hex = [hex stringByReplacingOccurrencesOfString:@":" withString:@""];
    NSMutableData *key = [NSMutableData data];
    for (NSUInteger i = 0; i + 1 < hex.length; i += 2) {
        unsigned int byte = 0;
        if (![[NSScanner scannerWithString:[hex substringWithRange:NSMakeRange(i, 2)]] scanHexInt:&byte]) {
            return nil;
        }
        uint8_t b = (uint8_t)byte;
        [key appendBytes:&b length:1];
    }
    return key.length > 0 ? key : nil;
}

- (NSData *)deobfuscateData:(NSData *)data algorithm:(NSString *)algorithm {
    NSData *key;
    NSUInteger obfuscatedLength;
    if ([algorithm isEqualToString:RDEPUBAlgorithmIDPFObfuscation]) {
        key = [self IDPFKey];
        obfuscatedLength = 1040;
    } else if ([algorithm isEqualToString:RDEPUBAlgorithmAdobeObfuscation]) {
        key = [self adobeKey];
        obfuscatedLength = 1024;
    } else {
        return data;
    }
    if (key.length == 0 || data.length == 0) {
        return data;
    }
    NSMutableData *result = [data mutableCopy];
    uint8_t *bytes = result.mutableBytes;
    const uint8_t *keyBytes = key.bytes;
    NSUInteger count = MIN(obfuscatedLength, result.length);
    for (NSUInteger i = 0; i < count; i++) {
        bytes[i] ^= keyBytes[i % key.length];
    }
    return result;
}

- (RDResourceTransformer)transformer {
    // The transformer owns the deobfuscator, which is not referenced elsewhere.
    RDEPUBDeobfuscator *strongRef = self;
    return ^RDResource *(RDResource *resource) {
        NSString *algorithm = RDJSONString(resource.link.properties.encrypted[@"algorithm"]);
        if (![algorithm isEqualToString:RDEPUBAlgorithmIDPFObfuscation] && ![algorithm isEqualToString:RDEPUBAlgorithmAdobeObfuscation]) {
            return resource;
        }
        return [[RDTransformingResource alloc] initWithResource:resource transform:^NSData *(NSData *data, NSError **error) {
            return [strongRef deobfuscateData:data algorithm:algorithm];
        }];
    };
}

@end
