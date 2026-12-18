//
//  RDXMLDocument.h
//  ReadiumOC
//
//  Minimal namespace-aware XML DOM built on top of NSXMLParser (available on iOS, unlike NSXMLDocument).
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSString *const RDXMLNamespaceOPF;
FOUNDATION_EXPORT NSString *const RDXMLNamespaceDC;
FOUNDATION_EXPORT NSString *const RDXMLNamespaceXHTML;
FOUNDATION_EXPORT NSString *const RDXMLNamespaceOPS;
FOUNDATION_EXPORT NSString *const RDXMLNamespaceNCX;
FOUNDATION_EXPORT NSString *const RDXMLNamespaceContainer;
FOUNDATION_EXPORT NSString *const RDXMLNamespaceEncryption;
FOUNDATION_EXPORT NSString *const RDXMLNamespaceSignature;

@interface RDXMLElement : NSObject

/// Local name, without prefix.
@property (nonatomic, readonly, copy) NSString *name;
@property (nonatomic, readonly, copy, nullable) NSString *namespaceURI;
/// Attributes, keyed by qualified name (e.g. `opf:role`, `xml:lang`, `id`).
@property (nonatomic, readonly, copy) NSDictionary<NSString *, NSString *> *attributes;
@property (nonatomic, readonly, weak, nullable) RDXMLElement *parent;
@property (nonatomic, readonly) NSArray<RDXMLElement *> *children;
/// Concatenated text of this element and its descendants.
@property (nonatomic, readonly) NSString *textContent;
/// Trimmed text content.
@property (nonatomic, readonly) NSString *trimmedText;

- (instancetype)initWithName:(NSString *)name namespaceURI:(nullable NSString *)namespaceURI attributes:(NSDictionary<NSString *, NSString *> *)attributes;

/// Returns the attribute with the given local name, ignoring any prefix (`id` matches `id`, `opf:id`...).
- (nullable NSString *)attributeForName:(NSString *)name;
/// Returns the attribute with the exact qualified name.
- (nullable NSString *)attributeForQualifiedName:(NSString *)qname;

- (nullable RDXMLElement *)firstChildNamed:(NSString *)name;
- (nullable RDXMLElement *)firstChildNamed:(NSString *)name namespaceURI:(nullable NSString *)namespaceURI;
- (NSArray<RDXMLElement *> *)childrenNamed:(NSString *)name;
- (NSArray<RDXMLElement *> *)childrenNamed:(NSString *)name namespaceURI:(nullable NSString *)namespaceURI;
/// Depth-first search of the descendants with the given local name.
- (NSArray<RDXMLElement *> *)descendantsNamed:(NSString *)name;
- (nullable RDXMLElement *)firstDescendantNamed:(NSString *)name;
/// Language of the element, inherited from the ancestors (`xml:lang`).
@property (nonatomic, readonly, nullable) NSString *language;

@end

@interface RDXMLDocument : NSObject

@property (nonatomic, readonly) RDXMLElement *root;

+ (nullable instancetype)documentWithData:(NSData *)data error:(NSError **)error;
+ (nullable instancetype)documentWithString:(NSString *)string error:(NSError **)error;

@end

NS_ASSUME_NONNULL_END
