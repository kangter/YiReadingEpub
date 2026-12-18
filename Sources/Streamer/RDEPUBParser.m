//
//  RDEPUBParser.m
//  ReadiumOC
//

#import "RDEPUBParser.h"
#import "RDXMLDocument.h"
#import "RDEPUBNavigationParser.h"
#import "RDEPUBDeobfuscator.h"
#import "RDEPUBPositionsService.h"

static NSString *RDTrim(NSString *string) {
    return [string stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

static NSArray<NSString *> *RDSplitSpaces(NSString *string) {
    NSMutableArray *result = [NSMutableArray array];
    for (NSString *part in [string componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]) {
        if (part.length > 0) {
            [result addObject:part];
        }
    }
    return result;
}

#pragma mark - OPF meta

/// A `<meta>` (EPUB 3 or EPUB 2) or Dublin Core element of the OPF metadata.
@interface RDOPFMeta : NSObject
@property (nonatomic, copy) NSString *property;
@property (nonatomic, copy) NSString *value;
@property (nonatomic, copy, nullable) NSString *identifier;
@property (nonatomic, copy, nullable) NSString *refines;
@property (nonatomic, copy, nullable) NSString *language;
@property (nonatomic, strong) RDXMLElement *element;
@end

@implementation RDOPFMeta
@end

/// Helper parsing the `<metadata>` element of an OPF.
@interface RDOPFMetadataParser : NSObject
- (instancetype)initWithMetadataElement:(RDXMLElement *)element packageElement:(RDXMLElement *)package displayOptions:(NSDictionary *)displayOptions;
- (RDMetadata *)metadata;
@property (nonatomic, readonly, nullable) NSString *coverItemID;
@property (nonatomic, readonly, nullable) NSString *uniqueIdentifier;
@end

@implementation RDOPFMetadataParser {
    RDXMLElement *_package;
    NSArray<RDXMLElement *> *_elements;
    NSDictionary *_displayOptions;
    /// Refining metas, indexed by the ID of the refined element.
    NSMutableDictionary<NSString *, NSMutableArray<RDOPFMeta *> *> *_refinements;
    /// Global metas (EPUB 3 `property` without `refines`, or EPUB 2 `name`/`content`).
    NSMutableArray<RDOPFMeta *> *_globalMetas;
    NSString *_defaultLanguage;
}

- (instancetype)initWithMetadataElement:(RDXMLElement *)element packageElement:(RDXMLElement *)package displayOptions:(NSDictionary *)displayOptions {
    if ((self = [super init])) {
        _package = package;
        _displayOptions = displayOptions ?: @{};
        NSMutableArray *elements = [NSMutableArray array];
        for (RDXMLElement *child in element.children) {
            // OPF 1.x wraps the metadata into `dc-metadata` and `x-metadata` elements.
            if ([child.name isEqualToString:@"dc-metadata"] || [child.name isEqualToString:@"x-metadata"]) {
                [elements addObjectsFromArray:child.children];
            } else {
                [elements addObject:child];
            }
        }
        _elements = elements;
        _refinements = [NSMutableDictionary dictionary];
        _globalMetas = [NSMutableArray array];
        [self parseMetas];
        _defaultLanguage = [self dcElementsNamed:@"language"].firstObject.trimmedText;
    }
    return self;
}

- (void)parseMetas {
    for (RDXMLElement *element in _elements) {
        if (![element.name isEqualToString:@"meta"]) {
            continue;
        }
        RDOPFMeta *meta = [[RDOPFMeta alloc] init];
        meta.element = element;
        meta.language = element.language;
        NSString *property = [element attributeForName:@"property"];
        if (property.length > 0) {
            meta.property = RDTrim(property);
            meta.value = element.trimmedText;
            meta.identifier = [element attributeForName:@"id"];
            NSString *refines = [element attributeForName:@"refines"];
            if (refines.length > 0) {
                meta.refines = [refines hasPrefix:@"#"] ? [refines substringFromIndex:1] : refines;
            }
        } else {
            NSString *name = [element attributeForName:@"name"];
            if (name.length == 0) {
                continue;
            }
            meta.property = RDTrim(name);
            meta.value = RDTrim([element attributeForName:@"content"] ?: element.textContent);
        }
        if (meta.refines) {
            NSMutableArray *list = _refinements[meta.refines];
            if (!list) {
                list = [NSMutableArray array];
                _refinements[meta.refines] = list;
            }
            [list addObject:meta];
        } else {
            [_globalMetas addObject:meta];
        }
    }
}

- (NSArray<RDXMLElement *> *)dcElementsNamed:(NSString *)name {
    NSMutableArray *result = [NSMutableArray array];
    for (RDXMLElement *element in _elements) {
        if ([element.name isEqualToString:name] && (!element.namespaceURI || [element.namespaceURI isEqualToString:RDXMLNamespaceDC])) {
            [result addObject:element];
        }
    }
    return result;
}

- (NSArray<RDOPFMeta *> *)refinementsOfElement:(RDXMLElement *)element property:(NSString *)property {
    NSString *identifier = [element attributeForName:@"id"];
    if (identifier.length == 0) {
        return @[];
    }
    NSMutableArray *result = [NSMutableArray array];
    for (RDOPFMeta *meta in _refinements[identifier]) {
        if ([meta.property isEqualToString:property]) {
            [result addObject:meta];
        }
    }
    return result;
}

- (NSString *)firstRefinementOfElement:(RDXMLElement *)element property:(NSString *)property {
    return [self refinementsOfElement:element property:property].firstObject.value;
}

- (NSString *)globalMeta:(NSString *)property {
    for (RDOPFMeta *meta in _globalMetas) {
        if ([meta.property isEqualToString:property]) {
            return meta.value;
        }
    }
    return nil;
}

- (NSArray<RDOPFMeta *> *)globalMetas:(NSString *)property {
    NSMutableArray *result = [NSMutableArray array];
    for (RDOPFMeta *meta in _globalMetas) {
        if ([meta.property isEqualToString:property]) {
            [result addObject:meta];
        }
    }
    return result;
}

/// Localized string of an element, including the `alternate-script` refinements.
- (RDLocalizedString *)localizedStringOfElement:(RDXMLElement *)element {
    NSString *value = element.trimmedText;
    if (value.length == 0) {
        return nil;
    }
    NSMutableDictionary *translations = [NSMutableDictionary dictionary];
    NSMutableArray *order = [NSMutableArray array];
    NSString *lang = element.language ?: _defaultLanguage ?: @"";
    translations[lang] = value;
    [order addObject:lang];
    for (RDOPFMeta *alternate in [self refinementsOfElement:element property:@"alternate-script"]) {
        NSString *altLang = alternate.language ?: @"";
        if (alternate.value.length > 0 && !translations[altLang]) {
            translations[altLang] = alternate.value;
            [order addObject:altLang];
        }
    }
    return [RDLocalizedString stringWithTranslations:translations order:order];
}

- (NSString *)uniqueIdentifier {
    NSString *uniqueID = [_package attributeForName:@"unique-identifier"];
    NSArray<RDXMLElement *> *identifiers = [self dcElementsNamed:@"identifier"];
    for (RDXMLElement *identifier in identifiers) {
        if (uniqueID.length > 0 && [[identifier attributeForName:@"id"] isEqualToString:uniqueID]) {
            return identifier.trimmedText;
        }
    }
    return identifiers.firstObject.trimmedText;
}

- (NSString *)coverItemID {
    return [self globalMeta:@"cover"];
}

#pragma mark Titles

- (RDXMLElement *)titleElementWithType:(NSString *)type {
    NSArray<RDXMLElement *> *titles = [self dcElementsNamed:@"title"];
    NSMutableArray<RDXMLElement *> *typed = [NSMutableArray array];
    for (RDXMLElement *title in titles) {
        if ([[self firstRefinementOfElement:title property:@"title-type"] isEqualToString:type]) {
            [typed addObject:title];
        }
    }
    [typed sortUsingComparator:^NSComparisonResult(RDXMLElement *a, RDXMLElement *b) {
        NSInteger sa = [[self firstRefinementOfElement:a property:@"display-seq"] integerValue];
        NSInteger sb = [[self firstRefinementOfElement:b property:@"display-seq"] integerValue];
        return sa < sb ? NSOrderedAscending : (sa > sb ? NSOrderedDescending : NSOrderedSame);
    }];
    if (typed.firstObject) {
        return typed.firstObject;
    }
    if ([type isEqualToString:@"main"]) {
        return titles.firstObject;
    }
    return nil;
}

#pragma mark Contributors

- (RDContributor *)contributorFromElement:(RDXMLElement *)element {
    RDLocalizedString *name = [self localizedStringOfElement:element];
    if (!name) {
        return nil;
    }
    RDContributor *contributor = [[RDContributor alloc] initWithName:name];
    contributor.sortAs = [element attributeForName:@"file-as"] ?: [self firstRefinementOfElement:element property:@"file-as"];
    NSMutableArray *roles = [NSMutableArray array];
    NSString *role = [element attributeForName:@"role"];
    if (role.length > 0) {
        [roles addObject:RDTrim(role)];
    }
    for (RDOPFMeta *meta in [self refinementsOfElement:element property:@"role"]) {
        if (meta.value.length > 0 && ![roles containsObject:meta.value]) {
            [roles addObject:meta.value];
        }
    }
    contributor.roles = roles;
    return contributor;
}

- (void)fillContributorsIn:(RDMetadata *)metadata {
    NSMutableDictionary<NSString *, NSMutableArray<RDContributor *> *> *byRole = [NSMutableDictionary dictionary];
    void (^add)(NSString *, RDContributor *) = ^(NSString *key, RDContributor *contributor) {
        NSMutableArray *list = byRole[key];
        if (!list) {
            list = [NSMutableArray array];
            byRole[key] = list;
        }
        [list addObject:contributor];
    };
    NSDictionary<NSString *, NSString *> *roleKeys = @{
        @"aut" : @"authors", @"trl" : @"translators", @"edt" : @"editors", @"art" : @"artists",
        @"ill" : @"illustrators", @"clr" : @"colorists", @"nrt" : @"narrators", @"pbl" : @"publishers",
    };
    for (NSString *elementName in @[ @"creator", @"contributor", @"publisher" ]) {
        for (RDXMLElement *element in [self dcElementsNamed:elementName]) {
            RDContributor *contributor = [self contributorFromElement:element];
            if (!contributor) {
                continue;
            }
            if ([elementName isEqualToString:@"publisher"]) {
                add(@"publishers", contributor);
                continue;
            }
            NSString *knownKey = nil;
            for (NSString *role in contributor.roles) {
                knownKey = roleKeys[role];
                if (knownKey) {
                    break;
                }
            }
            if (knownKey) {
                // The role is implied by the property.
                NSMutableArray *roles = [contributor.roles mutableCopy];
                for (NSString *role in contributor.roles) {
                    if ([roleKeys[role] isEqualToString:knownKey]) {
                        [roles removeObject:role];
                    }
                }
                contributor.roles = roles;
                add(knownKey, contributor);
            } else if (contributor.roles.count == 0 && [elementName isEqualToString:@"creator"]) {
                add(@"authors", contributor);
            } else {
                add(@"contributors", contributor);
            }
        }
    }
    metadata.authors = byRole[@"authors"] ?: @[];
    metadata.translators = byRole[@"translators"] ?: @[];
    metadata.editors = byRole[@"editors"] ?: @[];
    metadata.artists = byRole[@"artists"] ?: @[];
    metadata.illustrators = byRole[@"illustrators"] ?: @[];
    metadata.colorists = byRole[@"colorists"] ?: @[];
    metadata.narrators = byRole[@"narrators"] ?: @[];
    metadata.publishers = byRole[@"publishers"] ?: @[];
    metadata.contributors = byRole[@"contributors"] ?: @[];
}

#pragma mark Collections

- (void)fillCollectionsIn:(RDMetadata *)metadata {
    NSMutableArray *collections = [NSMutableArray array];
    NSMutableArray *series = [NSMutableArray array];
    for (RDOPFMeta *meta in [self globalMetas:@"belongs-to-collection"]) {
        if (meta.value.length == 0) {
            continue;
        }
        RDContributor *collection = [RDContributor contributorWithName:meta.value];
        NSString *position = [self firstRefinementOfElement:meta.element property:@"group-position"];
        if (position) {
            collection.position = @(position.doubleValue);
        }
        collection.identifier = [self firstRefinementOfElement:meta.element property:@"dcterms:identifier"];
        if ([[self firstRefinementOfElement:meta.element property:@"collection-type"] isEqualToString:@"series"]) {
            [series addObject:collection];
        } else {
            [collections addObject:collection];
        }
    }
    // Calibre extension.
    NSString *calibreSeries = [self globalMeta:@"calibre:series"];
    if (calibreSeries.length > 0) {
        RDContributor *collection = [RDContributor contributorWithName:calibreSeries];
        NSString *index = [self globalMeta:@"calibre:series_index"];
        if (index) {
            collection.position = @(index.doubleValue);
        }
        [series addObject:collection];
    }
    metadata.belongsToCollections = collections;
    metadata.belongsToSeries = series;
}

#pragma mark Presentation

- (RDPresentation *)presentation {
    RDPresentation *presentation = [[RDPresentation alloc] init];
    NSString *layout = [self globalMeta:@"rendition:layout"];
    if ([layout isEqualToString:@"pre-paginated"] || [[_displayOptions[@"fixed-layout"] lowercaseString] isEqualToString:@"true"]) {
        presentation.layout = RDLayoutFixed;
    } else {
        presentation.layout = RDLayoutReflowable;
    }
    NSString *flow = [self globalMeta:@"rendition:flow"];
    if ([flow isEqualToString:@"paginated"]) {
        presentation.overflow = @"paginated";
    } else if ([flow hasPrefix:@"scrolled"]) {
        presentation.overflow = @"scrolled";
        presentation.continuous = @([flow isEqualToString:@"scrolled-continuous"]);
    } else if (flow) {
        presentation.overflow = @"auto";
    }
    NSString *orientation = [self globalMeta:@"rendition:orientation"] ?: _displayOptions[@"orientation-lock"];
    if ([orientation isEqualToString:@"landscape"] || [orientation isEqualToString:@"landscape-only"]) {
        presentation.orientation = @"landscape";
    } else if ([orientation isEqualToString:@"portrait"] || [orientation isEqualToString:@"portrait-only"]) {
        presentation.orientation = @"portrait";
    } else if (orientation) {
        presentation.orientation = @"auto";
    }
    NSString *spread = [self globalMeta:@"rendition:spread"];
    if ([spread isEqualToString:@"none"]) {
        presentation.spread = @"none";
    } else if ([spread isEqualToString:@"landscape"]) {
        presentation.spread = @"landscape";
    } else if ([spread isEqualToString:@"portrait"] || [spread isEqualToString:@"both"]) {
        presentation.spread = @"both";
    } else if (spread) {
        presentation.spread = @"auto";
    }
    return presentation;
}

#pragma mark Metadata

- (RDMetadata *)metadata {
    RDMetadata *metadata = [[RDMetadata alloc] init];
    metadata.identifier = self.uniqueIdentifier;
    metadata.conformsTo = @[ RDProfileEPUB ];

    RDXMLElement *mainTitle = [self titleElementWithType:@"main"];
    if (mainTitle) {
        metadata.localizedTitle = [self localizedStringOfElement:mainTitle];
        NSString *sortAs = [self firstRefinementOfElement:mainTitle property:@"file-as"] ?: [mainTitle attributeForName:@"file-as"] ?: [self globalMeta:@"calibre:title_sort"];
        if (sortAs) {
            metadata.localizedSortAs = [RDLocalizedString stringWithString:sortAs];
        }
    }
    RDXMLElement *subtitle = [self titleElementWithType:@"subtitle"];
    if (subtitle) {
        metadata.localizedSubtitle = [self localizedStringOfElement:subtitle];
    }

    NSMutableArray *languages = [NSMutableArray array];
    for (RDXMLElement *language in [self dcElementsNamed:@"language"]) {
        if (language.trimmedText.length > 0) {
            [languages addObject:language.trimmedText];
        }
    }
    metadata.languages = languages;

    NSMutableArray *subjects = [NSMutableArray array];
    for (RDXMLElement *element in [self dcElementsNamed:@"subject"]) {
        RDLocalizedString *name = [self localizedStringOfElement:element];
        if (!name) {
            continue;
        }
        RDSubject *subject = [[RDSubject alloc] initWithName:name];
        subject.scheme = [element attributeForName:@"authority"] ?: [self firstRefinementOfElement:element property:@"authority"];
        subject.code = [element attributeForName:@"term"] ?: [self firstRefinementOfElement:element property:@"term"];
        subject.sortAs = [self firstRefinementOfElement:element property:@"file-as"];
        [subjects addObject:subject];
    }
    metadata.subjects = subjects;

    [self fillContributorsIn:metadata];
    [self fillCollectionsIn:metadata];

    metadata.descriptionText = [self dcElementsNamed:@"description"].firstObject.trimmedText;

    // Dates
    for (RDXMLElement *date in [self dcElementsNamed:@"date"]) {
        NSString *event = [date attributeForName:@"event"];
        NSDate *value = RDJSONDate(date.trimmedText);
        if (!value) {
            continue;
        }
        if ([event isEqualToString:@"modification"]) {
            metadata.modified = metadata.modified ?: value;
        } else if (!event || [event isEqualToString:@"publication"]) {
            metadata.published = metadata.published ?: value;
        }
    }
    NSDate *modified = RDJSONDate([self globalMeta:@"dcterms:modified"]);
    if (modified) {
        metadata.modified = modified;
    }

    NSString *pages = [self globalMeta:@"schema:numberOfPages"];
    if (pages.integerValue > 0) {
        metadata.numberOfPages = @(pages.integerValue);
    }
    NSString *duration = [self globalMeta:@"media:duration"];
    if (duration.length > 0) {
        metadata.duration = [self secondsFromClockValue:duration];
    }

    NSString *direction = [[_package firstChildNamed:@"spine"] attributeForName:@"page-progression-direction"];
    metadata.readingProgression = RDReadingProgressionFromString(direction);
    metadata.presentation = [self presentation];

    // Other EPUB 3 metadata, exposed as-is.
    NSMutableDictionary *other = [NSMutableDictionary dictionary];
    NSSet *handled = [NSSet setWithArray:@[ @"cover", @"belongs-to-collection", @"dcterms:modified", @"rendition:layout", @"rendition:flow",
                                            @"rendition:orientation", @"rendition:spread", @"schema:numberOfPages", @"media:duration",
                                            @"calibre:series", @"calibre:series_index", @"calibre:title_sort" ]];
    for (RDOPFMeta *meta in _globalMetas) {
        if (meta.value.length > 0 && ![handled containsObject:meta.property] && !other[meta.property]) {
            other[meta.property] = meta.value;
        }
    }
    metadata.otherMetadata = other;
    return metadata;
}

/// Parses a SMIL clock value (e.g. `0:32:29.500`, `12.5s`).
- (NSNumber *)secondsFromClockValue:(NSString *)value {
    NSArray<NSString *> *parts = [value componentsSeparatedByString:@":"];
    if (parts.count > 1) {
        double seconds = 0;
        for (NSString *part in parts) {
            seconds = seconds * 60 + part.doubleValue;
        }
        return @(seconds);
    }
    double number = value.doubleValue;
    if ([value hasSuffix:@"ms"]) {
        number /= 1000;
    } else if ([value hasSuffix:@"min"]) {
        number *= 60;
    } else if ([value hasSuffix:@"h"]) {
        number *= 3600;
    }
    return number > 0 ? @(number) : nil;
}

@end

#pragma mark - RDEPUBParser

@implementation RDEPUBParser

+ (NSDictionary<NSString *, NSDictionary *> *)encryptionsFromData:(NSData *)data {
    RDXMLDocument *document = [RDXMLDocument documentWithData:data error:nil];
    if (!document) {
        return @{};
    }
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    for (RDXMLElement *encryptedData in [document.root descendantsNamed:@"EncryptedData"]) {
        NSString *uri = [[[encryptedData firstChildNamed:@"CipherData"] firstChildNamed:@"CipherReference"] attributeForName:@"URI"];
        NSString *algorithm = [[encryptedData firstChildNamed:@"EncryptionMethod"] attributeForName:@"Algorithm"];
        if (uri.length == 0 || algorithm.length == 0) {
            continue;
        }
        NSMutableDictionary *encrypted = [NSMutableDictionary dictionary];
        encrypted[@"algorithm"] = algorithm;
        NSString *retrieval = [[[encryptedData firstChildNamed:@"KeyInfo"] firstChildNamed:@"RetrievalMethod"] attributeForName:@"URI"];
        if ([retrieval isEqualToString:@"license.lcpl#/encryption/content_key"]) {
            encrypted[@"scheme"] = @"http://readium.org/2014/01/lcp";
        }
        RDXMLElement *compression = [encryptedData firstDescendantNamed:@"Compression"];
        if (compression) {
            NSString *method = [compression attributeForName:@"Method"];
            encrypted[@"compression"] = [method isEqualToString:@"8"] ? @"deflate" : @"none";
            NSString *originalLength = [compression attributeForName:@"OriginalLength"];
            if (originalLength.longLongValue > 0) {
                encrypted[@"originalLength"] = @(originalLength.longLongValue);
            }
        }
        result[[RDHREF normalizeHREF:uri relativeTo:nil]] = encrypted;
    }
    return result;
}

+ (NSDictionary<NSString *, NSString *> *)displayOptionsFromData:(NSData *)data {
    RDXMLDocument *document = [RDXMLDocument documentWithData:data error:nil];
    NSMutableDictionary *options = [NSMutableDictionary dictionary];
    for (RDXMLElement *option in [document.root descendantsNamed:@"option"]) {
        NSString *name = [option attributeForName:@"name"];
        if (name.length > 0) {
            options[name] = option.trimmedText;
        }
    }
    return options;
}

+ (RDManifest *)manifestFromOPFData:(NSData *)data
                            opfHREF:(NSString *)opfHREF
                        encryptions:(NSDictionary<NSString *, NSDictionary *> *)encryptions
                     displayOptions:(NSDictionary<NSString *, NSString *> *)displayOptions
                              error:(NSError **)error {
    NSError *xmlError = nil;
    RDXMLDocument *document = [RDXMLDocument documentWithData:data error:&xmlError];
    if (!document || ![document.root.name isEqualToString:@"package"]) {
        RDSetError(error, RDMakeErrorWithUnderlying(RDErrorParsing, @"Invalid OPF package document", xmlError));
        return nil;
    }
    RDXMLElement *package = document.root;
    RDXMLElement *metadataElement = [package firstChildNamed:@"metadata"];
    RDOPFMetadataParser *metadataParser = [[RDOPFMetadataParser alloc] initWithMetadataElement:metadataElement packageElement:package displayOptions:displayOptions];
    RDMetadata *metadata = [metadataParser metadata];

    // Manifest items.
    NSMutableDictionary<NSString *, RDLink *> *itemsByID = [NSMutableDictionary dictionary];
    NSMutableArray<RDLink *> *items = [NSMutableArray array];
    NSMutableArray<NSString *> *itemIDs = [NSMutableArray array];
    NSString *coverID = metadataParser.coverItemID;
    for (RDXMLElement *item in [[package firstChildNamed:@"manifest"] childrenNamed:@"item"]) {
        NSString *rawHREF = [item attributeForName:@"href"];
        if (rawHREF.length == 0) {
            continue;
        }
        NSString *href = [RDHREF normalizeHREF:rawHREF relativeTo:opfHREF];
        NSString *itemID = [item attributeForName:@"id"] ?: href;
        NSString *mediaType = [item attributeForName:@"media-type"];
        NSArray<NSString *> *properties = RDSplitSpaces([item attributeForName:@"properties"] ?: @"");
        NSMutableArray *rels = [NSMutableArray array];
        NSMutableArray *contains = [NSMutableArray array];
        for (NSString *property in properties) {
            if ([property isEqualToString:@"cover-image"]) {
                [rels addObject:@"cover"];
            } else if ([property isEqualToString:@"nav"]) {
                [rels addObject:@"contents"];
            } else if ([property isEqualToString:@"scripted"]) {
                [contains addObject:@"js"];
            } else if ([@[ @"mathml", @"svg", @"remote-resources", @"xmp" ] containsObject:property]) {
                [contains addObject:property];
            }
        }
        if (coverID && [itemID isEqualToString:coverID] && ![rels containsObject:@"cover"]) {
            [rels addObject:@"cover"];
        }
        RDLink *link = [RDLink linkWithHREF:href type:mediaType.length > 0 ? mediaType : [RDMediaType mediaTypeForPath:href].string title:nil rels:rels];
        NSMutableDictionary *linkProperties = [NSMutableDictionary dictionary];
        if (contains.count > 0) {
            linkProperties[@"contains"] = contains;
        }
        NSDictionary *encrypted = encryptions[href];
        if (encrypted) {
            linkProperties[@"encrypted"] = encrypted;
        }
        if (linkProperties.count > 0) {
            [link addProperties:linkProperties];
        }
        itemsByID[itemID] = link;
        [items addObject:link];
        [itemIDs addObject:itemID];
    }

    // Spine.
    NSMutableArray<RDLink *> *readingOrder = [NSMutableArray array];
    NSMutableSet<NSString *> *readingOrderIDs = [NSMutableSet set];
    for (RDXMLElement *itemref in [[package firstChildNamed:@"spine"] childrenNamed:@"itemref"]) {
        NSString *idref = [itemref attributeForName:@"idref"];
        RDLink *link = idref ? itemsByID[idref] : nil;
        if (!link || [[itemref attributeForName:@"linear"] isEqualToString:@"no"] || [readingOrderIDs containsObject:idref]) {
            continue;
        }
        NSMutableDictionary *linkProperties = [NSMutableDictionary dictionary];
        for (NSString *property in RDSplitSpaces([itemref attributeForName:@"properties"] ?: @"")) {
            if ([property hasSuffix:@"page-spread-left"]) {
                linkProperties[@"page"] = @"left";
            } else if ([property hasSuffix:@"page-spread-right"]) {
                linkProperties[@"page"] = @"right";
            } else if ([property hasSuffix:@"page-spread-center"]) {
                linkProperties[@"page"] = @"center";
            } else if ([property isEqualToString:@"rendition:layout-pre-paginated"]) {
                linkProperties[@"layout"] = @"fixed";
            } else if ([property isEqualToString:@"rendition:layout-reflowable"]) {
                linkProperties[@"layout"] = @"reflowable";
            }
        }
        if (linkProperties.count > 0) {
            [link addProperties:linkProperties];
        }
        [readingOrder addObject:link];
        [readingOrderIDs addObject:idref];
    }
    NSMutableArray<RDLink *> *resources = [NSMutableArray array];
    for (NSUInteger i = 0; i < items.count; i++) {
        if (![readingOrderIDs containsObject:itemIDs[i]]) {
            [resources addObject:items[i]];
        }
    }

    if (!metadata.localizedTitle) {
        metadata.localizedTitle = [RDLocalizedString stringWithString:opfHREF.lastPathComponent.stringByDeletingPathExtension];
    }
    return [[RDManifest alloc] initWithMetadata:metadata
                                          links:@[]
                                   readingOrder:readingOrder
                                      resources:resources
                                tableOfContents:@[]
                                 subcollections:nil];
}

- (RDPublicationBuilder *)parseAsset:(RDPublicationAsset *)asset error:(NSError **)error {
    if (![asset.mediaType matches:RDMediaType.EPUB]) {
        return nil;
    }
    RDFetcher *fetcher = asset.fetcher;

    // Container.
    NSError *readError = nil;
    NSData *containerData = [[fetcher resourceForHREF:@"META-INF/container.xml"] readWithError:&readError];
    RDXMLDocument *container = containerData ? [RDXMLDocument documentWithData:containerData error:nil] : nil;
    NSString *opfPath = nil;
    for (RDXMLElement *rootfile in [container.root descendantsNamed:@"rootfile"]) {
        NSString *type = [rootfile attributeForName:@"media-type"];
        if (!type || [type isEqualToString:@"application/oebps-package+xml"]) {
            opfPath = [rootfile attributeForName:@"full-path"];
            break;
        }
    }
    if (opfPath.length == 0) {
        // Fallback: first OPF found in the container.
        for (RDLink *link in fetcher.links) {
            if ([link.href.pathExtension.lowercaseString isEqualToString:@"opf"]) {
                opfPath = link.href;
                break;
            }
        }
    }
    if (opfPath.length == 0) {
        RDSetError(error, RDMakeErrorWithUnderlying(RDErrorParsing, @"Cannot find the OPF package document in META-INF/container.xml", readError));
        return nil;
    }
    NSString *opfHREF = [RDHREF normalizeHREF:opfPath relativeTo:nil];
    NSData *opfData = [[fetcher resourceForHREF:opfHREF] readWithError:&readError];
    if (!opfData) {
        RDSetError(error, RDMakeErrorWithUnderlying(RDErrorParsing, [NSString stringWithFormat:@"Cannot read the package document %@", opfHREF], readError));
        return nil;
    }

    NSData *encryptionData = [[fetcher resourceForHREF:@"META-INF/encryption.xml"] readWithError:nil];
    NSDictionary *encryptions = encryptionData ? [RDEPUBParser encryptionsFromData:encryptionData] : @{};
    NSData *displayOptionsData = [[fetcher resourceForHREF:@"META-INF/com.apple.ibooks.display-options.xml"] readWithError:nil]
        ?: [[fetcher resourceForHREF:@"META-INF/com.kobobooks.display-options.xml"] readWithError:nil];
    NSDictionary *displayOptions = displayOptionsData ? [RDEPUBParser displayOptionsFromData:displayOptionsData] : @{};

    RDManifest *manifest = [RDEPUBParser manifestFromOPFData:opfData opfHREF:opfHREF encryptions:encryptions displayOptions:displayOptions error:error];
    if (!manifest) {
        return nil;
    }
    if (manifest.readingOrder.count == 0) {
        RDSetError(error, RDMakeError(RDErrorParsing, @"The EPUB spine is empty"));
        return nil;
    }

    // Archive properties (entry length...) known by the fetcher, used by the positions service.
    NSMutableDictionary<NSString *, RDLink *> *fetcherLinks = [NSMutableDictionary dictionary];
    for (RDLink *link in fetcher.links) {
        fetcherLinks[link.href] = link;
    }
    for (NSArray<RDLink *> *links in @[ manifest.readingOrder, manifest.resources ]) {
        for (RDLink *link in links) {
            NSDictionary *archive = fetcherLinks[link.href].properties.archive;
            if (archive) {
                [link addProperties:@{ @"archive" : archive }];
            }
        }
    }

    // Navigation.
    NSMutableDictionary<NSString *, NSArray<RDLink *> *> *subcollections = [NSMutableDictionary dictionary];
    NSArray<RDLink *> *toc = @[];
    RDLink *navLink = nil;
    for (RDLink *link in [manifest.readingOrder arrayByAddingObjectsFromArray:manifest.resources]) {
        if ([link hasRel:@"contents"]) {
            navLink = link;
            break;
        }
    }
    if (navLink) {
        NSData *navData = [[fetcher resourceForLink:navLink] readWithError:nil];
        if (navData) {
            NSDictionary *navs = [RDEPUBNavigationParser parseNavigationDocument:navData href:navLink.href];
            toc = navs[@"toc"] ?: @[];
            if ([navs[@"page-list"] count] > 0) subcollections[RDCollectionRolePageList] = navs[@"page-list"];
            if ([navs[@"landmarks"] count] > 0) subcollections[RDCollectionRoleLandmarks] = navs[@"landmarks"];
            if ([navs[@"loi"] count] > 0) subcollections[RDCollectionRoleListOfIllustrations] = navs[@"loi"];
            if ([navs[@"lot"] count] > 0) subcollections[RDCollectionRoleListOfTables] = navs[@"lot"];
            if ([navs[@"loa"] count] > 0) subcollections[RDCollectionRoleListOfAudioClips] = navs[@"loa"];
            if ([navs[@"lov"] count] > 0) subcollections[RDCollectionRoleListOfVideoClips] = navs[@"lov"];
        }
    }
    if (toc.count == 0 || !subcollections[RDCollectionRolePageList]) {
        RDLink *ncxLink = [manifest.resources rd_firstLinkMatchingMediaType:RDMediaType.NCX];
        NSData *ncxData = ncxLink ? [[fetcher resourceForLink:ncxLink] readWithError:nil] : nil;
        if (ncxData) {
            NSDictionary *ncx = [RDEPUBNavigationParser parseNCX:ncxData href:ncxLink.href];
            if (toc.count == 0) {
                toc = ncx[@"toc"] ?: @[];
            }
            if (!subcollections[RDCollectionRolePageList] && [ncx[@"page-list"] count] > 0) {
                subcollections[RDCollectionRolePageList] = ncx[@"page-list"];
            }
        }
    }
    manifest.tableOfContents = toc;
    manifest.subcollections = subcollections;

    // Titles of the reading order resources, from the table of contents.
    NSArray<RDLink *> *flatTOC = [toc rd_flattenedLinks];
    for (RDLink *link in manifest.readingOrder) {
        if (link.title) {
            continue;
        }
        for (RDLink *entry in flatTOC) {
            if ([entry.hrefWithoutFragment isEqualToString:link.href] && entry.title) {
                link.title = entry.title;
                break;
            }
        }
    }

    // Fonts deobfuscation.
    RDFetcher *publicationFetcher = fetcher;
    BOOL hasObfuscatedResources = NO;
    for (NSDictionary *encrypted in encryptions.allValues) {
        NSString *algorithm = encrypted[@"algorithm"];
        if ([algorithm isEqualToString:RDEPUBAlgorithmIDPFObfuscation] || [algorithm isEqualToString:RDEPUBAlgorithmAdobeObfuscation]) {
            hasObfuscatedResources = YES;
            break;
        }
    }
    if (hasObfuscatedResources && manifest.metadata.identifier.length > 0) {
        RDEPUBDeobfuscator *deobfuscator = [[RDEPUBDeobfuscator alloc] initWithPublicationIdentifier:manifest.metadata.identifier];
        publicationFetcher = [[RDTransformingFetcher alloc] initWithFetcher:fetcher transformers:@[ [deobfuscator transformer] ]];
    }

    RDPublicationServicesBuilder *services = [[RDPublicationServicesBuilder alloc] init];
    services.positionsServiceFactory = [RDEPUBPositionsService factory];
    return [[RDPublicationBuilder alloc] initWithManifest:manifest fetcher:publicationFetcher servicesBuilder:services];
}

@end
