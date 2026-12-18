//
//  RDEPUBPositionsService.h
//  ReadiumOC
//
//  Positions of an EPUB publication: one position per 1024 bytes of each reflowable resource,
//  and one position per fixed-layout resource (same algorithm as the other Readium toolkits).
//

#import <Foundation/Foundation.h>
#import "ReadiumOCShared.h"

NS_ASSUME_NONNULL_BEGIN

@interface RDEPUBPositionsService : NSObject <RDPositionsService>

/// Number of bytes per position in reflowable resources (1024 by default).
@property (nonatomic, assign) NSUInteger reflowablePositionLength;

- (instancetype)initWithPublication:(RDPublication *)publication;
+ (RDServiceFactory)factory;

@end

NS_ASSUME_NONNULL_END
