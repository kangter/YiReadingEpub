//
//  RDError.h
//  ReadiumOC
//
//  Error domain & codes shared by all ReadiumOC modules.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSErrorDomain const RDErrorDomain;

typedef NS_ERROR_ENUM(RDErrorDomain, RDErrorCode) {
    RDErrorUnknown = 0,
    /// The requested resource or entry was not found.
    RDErrorNotFound = 1,
    /// The asset format is not supported by any parser.
    RDErrorUnsupportedFormat = 2,
    /// The content could not be parsed (malformed XML/JSON...).
    RDErrorParsing = 3,
    /// An I/O error occurred while reading a file.
    RDErrorIO = 4,
    /// Access to the resource is forbidden (e.g. DRM).
    RDErrorForbidden = 5,
    /// The operation was cancelled.
    RDErrorCancelled = 6,
    /// A requested range is out of bounds.
    RDErrorOutOfRange = 7,
    /// The resource or service is not available.
    RDErrorUnavailable = 8,
};

/// Creates an NSError in the ReadiumOC domain.
FOUNDATION_EXPORT NSError *RDMakeError(RDErrorCode code, NSString *_Nullable description);

/// Creates an NSError in the ReadiumOC domain wrapping an underlying error.
FOUNDATION_EXPORT NSError *RDMakeErrorWithUnderlying(RDErrorCode code, NSString *_Nullable description, NSError *_Nullable underlying);

/// Sets `*outError` if `outError` is not NULL. Always returns NO / nil-friendly.
FOUNDATION_EXPORT void RDSetError(NSError *_Nullable *_Nullable outError, NSError *error);

NS_ASSUME_NONNULL_END
