//
//  RDJSON.h
//  ReadiumOC
//
//  Helpers for parsing and serializing loosely-typed JSON values.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Protocol adopted by models that can be serialized to a JSON-compatible object.
@protocol RDJSONSerializable <NSObject>
/// Returns a JSON-compatible object (NSDictionary, NSArray, NSString, NSNumber).
- (id)JSON;
@end

FOUNDATION_EXPORT NSString *_Nullable RDJSONString(id _Nullable value);
FOUNDATION_EXPORT NSNumber *_Nullable RDJSONNumber(id _Nullable value);
/// Returns a positive (> 0) number or nil.
FOUNDATION_EXPORT NSNumber *_Nullable RDJSONPositiveNumber(id _Nullable value);
FOUNDATION_EXPORT NSNumber *_Nullable RDJSONBool(id _Nullable value);
FOUNDATION_EXPORT NSDictionary *_Nullable RDJSONDictionary(id _Nullable value);
/// Returns the value as an array. A single non-array value is wrapped in an array.
FOUNDATION_EXPORT NSArray *RDJSONArray(id _Nullable value);
/// Returns an array of strings, accepting a single string or an array.
FOUNDATION_EXPORT NSArray<NSString *> *RDJSONStringArray(id _Nullable value);
/// Parses an ISO 8601 date (full date-time, date only or year only).
FOUNDATION_EXPORT NSDate *_Nullable RDJSONDate(id _Nullable value);
/// Formats a date as ISO 8601.
FOUNDATION_EXPORT NSString *RDJSONDateString(NSDate *date);

/// Sets `value` for `key` only if the value is not nil and not an empty collection/string.
FOUNDATION_EXPORT void RDJSONSet(NSMutableDictionary *dict, NSString *key, id _Nullable value);

/// Serializes a JSON object to a string.
FOUNDATION_EXPORT NSString *_Nullable RDJSONStringify(id _Nullable object, BOOL pretty);
/// Parses a JSON string.
FOUNDATION_EXPORT id _Nullable RDJSONParse(NSString *_Nullable string);
/// Maps an array of RDJSONSerializable objects to their JSON.
FOUNDATION_EXPORT NSArray *RDJSONArrayOfObjects(NSArray<id<RDJSONSerializable>> *_Nullable objects);

NS_ASSUME_NONNULL_END
