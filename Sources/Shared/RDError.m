//
//  RDError.m
//  ReadiumOC
//

#import "RDError.h"

NSErrorDomain const RDErrorDomain = @"org.readium.oc.error";

NSError *RDMakeError(RDErrorCode code, NSString *description) {
    return RDMakeErrorWithUnderlying(code, description, nil);
}

NSError *RDMakeErrorWithUnderlying(RDErrorCode code, NSString *description, NSError *underlying) {
    NSMutableDictionary *info = [NSMutableDictionary dictionary];
    if (description.length > 0) {
        info[NSLocalizedDescriptionKey] = description;
    }
    if (underlying) {
        info[NSUnderlyingErrorKey] = underlying;
    }
    return [NSError errorWithDomain:RDErrorDomain code:code userInfo:info];
}

void RDSetError(NSError **outError, NSError *error) {
    if (outError) {
        *outError = error;
    }
}
