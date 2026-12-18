//
//  RDMetadata.m
//  ReadiumOC
//

#import "RDMetadata.h"

NSString *RDReadingProgressionToString(RDReadingProgression progression) {
    switch (progression) {
        case RDReadingProgressionLTR: return @"ltr";
        case RDReadingProgressionRTL: return @"rtl";
        case RDReadingProgressionTTB: return @"ttb";
        case RDReadingProgressionBTT: return @"btt";
        case RDReadingProgressionAuto: return @"auto";
    }
    return @"auto";
}

RDReadingProgression RDReadingProgressionFromString(NSString *string) {
    NSString *s = string.lowercaseString;
    if ([s isEqualToString:@"ltr"]) return RDReadingProgressionLTR;
    if ([s isEqualToString:@"rtl"]) return RDReadingProgressionRTL;
    if ([s isEqualToString:@"ttb"]) return RDReadingProgressionTTB;
    if ([s isEqualToString:@"btt"]) return RDReadingProgressionBTT;
    return RDReadingProgressionAuto;
}

NSString *RDLayoutToString(RDLayout layout) {
    switch (layout) {
        case RDLayoutFixed: return @"fixed";
        case RDLayoutScrolled: return @"scrolled";
        case RDLayoutReflowable: return @"reflowable";
    }
    return @"reflowable";
}

RDLayout RDLayoutFromString(NSString *string) {
    NSString *s = string.lowercaseString;
    if ([s isEqualToString:@"fixed"] || [s isEqualToString:@"pre-paginated"]) return RDLayoutFixed;
    if ([s isEqualToString:@"scrolled"]) return RDLayoutScrolled;
    return RDLayoutReflowable;
}

@implementation RDPresentation

+ (instancetype)presentationWithJSON:(id)json {
    NSDictionary *dict = RDJSONDictionary(json);
    RDPresentation *p = [[self alloc] init];
    p.clipped = RDJSONBool(dict[@"clipped"]);
    p.continuous = RDJSONBool(dict[@"continuous"]);
    p.fit = RDJSONString(dict[@"fit"]);
    p.orientation = RDJSONString(dict[@"orientation"]);
    p.overflow = RDJSONString(dict[@"overflow"]);
    p.spread = RDJSONString(dict[@"spread"]);
    p.layout = RDLayoutFromString(RDJSONString(dict[@"layout"]));
    return p;
}

- (id)JSON {
    NSMutableDictionary *json = [NSMutableDictionary dictionary];
    RDJSONSet(json, @"clipped", self.clipped);
    RDJSONSet(json, @"continuous", self.continuous);
    RDJSONSet(json, @"fit", self.fit);
    RDJSONSet(json, @"orientation", self.orientation);
    RDJSONSet(json, @"overflow", self.overflow);
    RDJSONSet(json, @"spread", self.spread);
    if (self.layout != RDLayoutReflowable) {
        json[@"layout"] = RDLayoutToString(self.layout);
    }
    return json;
}

- (id)copyWithZone:(NSZone *)zone {
    RDPresentation *p = [[RDPresentation alloc] init];
    p.clipped = self.clipped;
    p.continuous = self.continuous;
    p.fit = self.fit;
    p.orientation = self.orientation;
    p.overflow = self.overflow;
    p.spread = self.spread;
    p.layout = self.layout;
    return p;
}

@end

@implementation RDMetadata

static NSArray<NSString *> *RDMetadataKnownKeys(void) {
    return @[ @"identifier", @"@type", @"conformsTo", @"title", @"subtitle", @"sortAs", @"modified", @"published",
              @"language", @"subject", @"author", @"translator", @"editor", @"artist", @"illustrator", @"letterer",
              @"penciler", @"colorist", @"inker", @"narrator", @"contributor", @"publisher", @"imprint",
              @"readingProgression", @"description", @"duration", @"numberOfPages", @"belongsTo", @"presentation",
              @"rendition" ];
}

- (instancetype)init {
    if ((self = [super init])) {
        _conformsTo = @[];
        _languages = @[];
        _subjects = @[];
        _authors = @[];
        _translators = @[];
        _editors = @[];
        _artists = @[];
        _illustrators = @[];
        _letterers = @[];
        _pencilers = @[];
        _colorists = @[];
        _inkers = @[];
        _narrators = @[];
        _contributors = @[];
        _publishers = @[];
        _imprints = @[];
        _belongsToCollections = @[];
        _belongsToSeries = @[];
        _presentation = [[RDPresentation alloc] init];
        _otherMetadata = @{};
    }
    return self;
}

+ (instancetype)metadataWithJSON:(id)json normalizeHREF:(NSString *(^)(NSString *))normalizeHREF {
    NSDictionary *dict = RDJSONDictionary(json);
    if (!dict) {
        return nil;
    }
    RDMetadata *m = [[self alloc] init];
    m.identifier = RDJSONString(dict[@"identifier"]);
    m.type = RDJSONString(dict[@"@type"]);
    m.conformsTo = RDJSONStringArray(dict[@"conformsTo"]);
    m.localizedTitle = [RDLocalizedString stringWithJSON:dict[@"title"]];
    m.localizedSubtitle = [RDLocalizedString stringWithJSON:dict[@"subtitle"]];
    m.localizedSortAs = [RDLocalizedString stringWithJSON:dict[@"sortAs"]];
    m.modified = RDJSONDate(dict[@"modified"]);
    m.published = RDJSONDate(dict[@"published"]);
    m.languages = RDJSONStringArray(dict[@"language"]);
    m.subjects = [RDSubject subjectsWithJSON:dict[@"subject"] normalizeHREF:normalizeHREF];
    m.authors = [RDContributor contributorsWithJSON:dict[@"author"] normalizeHREF:normalizeHREF];
    m.translators = [RDContributor contributorsWithJSON:dict[@"translator"] normalizeHREF:normalizeHREF];
    m.editors = [RDContributor contributorsWithJSON:dict[@"editor"] normalizeHREF:normalizeHREF];
    m.artists = [RDContributor contributorsWithJSON:dict[@"artist"] normalizeHREF:normalizeHREF];
    m.illustrators = [RDContributor contributorsWithJSON:dict[@"illustrator"] normalizeHREF:normalizeHREF];
    m.letterers = [RDContributor contributorsWithJSON:dict[@"letterer"] normalizeHREF:normalizeHREF];
    m.pencilers = [RDContributor contributorsWithJSON:dict[@"penciler"] normalizeHREF:normalizeHREF];
    m.colorists = [RDContributor contributorsWithJSON:dict[@"colorist"] normalizeHREF:normalizeHREF];
    m.inkers = [RDContributor contributorsWithJSON:dict[@"inker"] normalizeHREF:normalizeHREF];
    m.narrators = [RDContributor contributorsWithJSON:dict[@"narrator"] normalizeHREF:normalizeHREF];
    m.contributors = [RDContributor contributorsWithJSON:dict[@"contributor"] normalizeHREF:normalizeHREF];
    m.publishers = [RDContributor contributorsWithJSON:dict[@"publisher"] normalizeHREF:normalizeHREF];
    m.imprints = [RDContributor contributorsWithJSON:dict[@"imprint"] normalizeHREF:normalizeHREF];
    m.readingProgression = RDReadingProgressionFromString(RDJSONString(dict[@"readingProgression"]));
    m.descriptionText = RDJSONString(dict[@"description"]);
    m.duration = RDJSONPositiveNumber(dict[@"duration"]);
    m.numberOfPages = RDJSONPositiveNumber(dict[@"numberOfPages"]);
    NSDictionary *belongsTo = RDJSONDictionary(dict[@"belongsTo"]);
    m.belongsToCollections = [RDContributor contributorsWithJSON:belongsTo[@"collection"] normalizeHREF:normalizeHREF];
    m.belongsToSeries = [RDContributor contributorsWithJSON:belongsTo[@"series"] normalizeHREF:normalizeHREF];
    m.presentation = [RDPresentation presentationWithJSON:dict[@"presentation"] ?: dict[@"rendition"]];

    NSMutableDictionary *other = [dict mutableCopy];
    [other removeObjectsForKeys:RDMetadataKnownKeys()];
    m.otherMetadata = other;
    return m;
}

- (NSString *)title {
    return self.localizedTitle.string;
}

- (NSString *)subtitle {
    return self.localizedSubtitle.string;
}

- (NSString *)sortAs {
    return self.localizedSortAs.string;
}

- (RDReadingProgression)effectiveReadingProgression {
    if (self.readingProgression != RDReadingProgressionAuto) {
        return self.readingProgression;
    }
    NSString *language = self.languages.firstObject.lowercaseString;
    if (language.length == 0) {
        return RDReadingProgressionLTR;
    }
    NSString *primary = [language componentsSeparatedByString:@"-"].firstObject;
    if ([@[ @"ar", @"fa", @"he", @"ur", @"yi", @"ps", @"sd", @"ug" ] containsObject:primary]) {
        return RDReadingProgressionRTL;
    }
    return RDReadingProgressionLTR;
}

- (id)JSON {
    NSMutableDictionary *json = [self.otherMetadata mutableCopy];
    RDJSONSet(json, @"identifier", self.identifier);
    RDJSONSet(json, @"@type", self.type);
    RDJSONSet(json, @"conformsTo", self.conformsTo);
    RDJSONSet(json, @"title", self.localizedTitle.JSON);
    RDJSONSet(json, @"subtitle", self.localizedSubtitle.JSON);
    RDJSONSet(json, @"sortAs", self.localizedSortAs.JSON);
    if (self.modified) {
        json[@"modified"] = RDJSONDateString(self.modified);
    }
    if (self.published) {
        json[@"published"] = RDJSONDateString(self.published);
    }
    RDJSONSet(json, @"language", self.languages);
    RDJSONSet(json, @"subject", RDJSONArrayOfObjects(self.subjects));
    RDJSONSet(json, @"author", RDJSONArrayOfObjects(self.authors));
    RDJSONSet(json, @"translator", RDJSONArrayOfObjects(self.translators));
    RDJSONSet(json, @"editor", RDJSONArrayOfObjects(self.editors));
    RDJSONSet(json, @"artist", RDJSONArrayOfObjects(self.artists));
    RDJSONSet(json, @"illustrator", RDJSONArrayOfObjects(self.illustrators));
    RDJSONSet(json, @"letterer", RDJSONArrayOfObjects(self.letterers));
    RDJSONSet(json, @"penciler", RDJSONArrayOfObjects(self.pencilers));
    RDJSONSet(json, @"colorist", RDJSONArrayOfObjects(self.colorists));
    RDJSONSet(json, @"inker", RDJSONArrayOfObjects(self.inkers));
    RDJSONSet(json, @"narrator", RDJSONArrayOfObjects(self.narrators));
    RDJSONSet(json, @"contributor", RDJSONArrayOfObjects(self.contributors));
    RDJSONSet(json, @"publisher", RDJSONArrayOfObjects(self.publishers));
    RDJSONSet(json, @"imprint", RDJSONArrayOfObjects(self.imprints));
    if (self.readingProgression != RDReadingProgressionAuto) {
        json[@"readingProgression"] = RDReadingProgressionToString(self.readingProgression);
    }
    RDJSONSet(json, @"description", self.descriptionText);
    RDJSONSet(json, @"duration", self.duration);
    RDJSONSet(json, @"numberOfPages", self.numberOfPages);
    NSMutableDictionary *belongsTo = [NSMutableDictionary dictionary];
    RDJSONSet(belongsTo, @"collection", RDJSONArrayOfObjects(self.belongsToCollections));
    RDJSONSet(belongsTo, @"series", RDJSONArrayOfObjects(self.belongsToSeries));
    RDJSONSet(json, @"belongsTo", belongsTo);
    RDJSONSet(json, @"presentation", self.presentation.JSON);
    return json;
}

- (id)copyWithZone:(NSZone *)zone {
    RDMetadata *m = [[RDMetadata alloc] init];
    m.identifier = self.identifier;
    m.type = self.type;
    m.conformsTo = self.conformsTo;
    m.localizedTitle = self.localizedTitle;
    m.localizedSubtitle = self.localizedSubtitle;
    m.localizedSortAs = self.localizedSortAs;
    m.modified = self.modified;
    m.published = self.published;
    m.languages = self.languages;
    m.subjects = self.subjects;
    m.authors = self.authors;
    m.translators = self.translators;
    m.editors = self.editors;
    m.artists = self.artists;
    m.illustrators = self.illustrators;
    m.letterers = self.letterers;
    m.pencilers = self.pencilers;
    m.colorists = self.colorists;
    m.inkers = self.inkers;
    m.narrators = self.narrators;
    m.contributors = self.contributors;
    m.publishers = self.publishers;
    m.imprints = self.imprints;
    m.readingProgression = self.readingProgression;
    m.descriptionText = self.descriptionText;
    m.duration = self.duration;
    m.numberOfPages = self.numberOfPages;
    m.belongsToCollections = self.belongsToCollections;
    m.belongsToSeries = self.belongsToSeries;
    m.presentation = [self.presentation copy];
    m.otherMetadata = self.otherMetadata;
    return m;
}

@end
