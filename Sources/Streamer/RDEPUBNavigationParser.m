//
//  RDEPUBNavigationParser.m
//  ReadiumOC
//

#import "RDEPUBNavigationParser.h"

@implementation RDEPUBNavigationParser

#pragma mark - EPUB 3 Navigation Document

+ (NSDictionary<NSString *, NSArray<RDLink *> *> *)parseNavigationDocument:(NSData *)data href:(NSString *)href {
    RDXMLDocument *document = [RDXMLDocument documentWithData:data error:nil];
    if (!document) {
        return @{};
    }
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    for (RDXMLElement *nav in [document.root descendantsNamed:@"nav"]) {
        NSString *types = [nav attributeForName:@"type"];
        if (types.length == 0) {
            continue;
        }
        RDXMLElement *ol = [nav firstChildNamed:@"ol"] ?: [nav firstDescendantNamed:@"ol"];
        if (!ol) {
            continue;
        }
        NSArray<RDLink *> *links = [self linksFromOrderedList:ol href:href];
        for (NSString *type in [types componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceCharacterSet]) {
            if (type.length > 0 && !result[type]) {
                result[type] = links;
            }
        }
    }
    return result;
}

+ (NSArray<RDLink *> *)linksFromOrderedList:(RDXMLElement *)ol href:(NSString *)baseHREF {
    NSMutableArray<RDLink *> *links = [NSMutableArray array];
    for (RDXMLElement *li in [ol childrenNamed:@"li"]) {
        RDXMLElement *label = [li firstChildNamed:@"a"] ?: [li firstChildNamed:@"span"];
        RDXMLElement *childList = [li firstChildNamed:@"ol"];
        NSArray<RDLink *> *children = childList ? [self linksFromOrderedList:childList href:baseHREF] : @[];
        NSString *rawHREF = [[label attributeForName:@"href"] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        NSString *title = label.trimmedText;
        if (title.length == 0) {
            title = [label attributeForName:@"title"];
        }
        if (rawHREF.length == 0 && children.count == 0) {
            continue;
        }
        NSString *href = rawHREF.length > 0 ? [RDHREF normalizeHREF:rawHREF relativeTo:baseHREF] : @"#";
        RDLink *link = [RDLink linkWithHREF:href type:nil title:title.length > 0 ? title : nil rels:nil];
        link.children = children;
        [links addObject:link];
    }
    return links;
}

#pragma mark - NCX

+ (NSDictionary<NSString *, NSArray<RDLink *> *> *)parseNCX:(NSData *)data href:(NSString *)href {
    RDXMLDocument *document = [RDXMLDocument documentWithData:data error:nil];
    if (!document) {
        return @{};
    }
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    RDXMLElement *navMap = [document.root firstChildNamed:@"navMap"];
    if (navMap) {
        result[@"toc"] = [self linksFromNavPoints:[navMap childrenNamed:@"navPoint"] href:href];
    }
    RDXMLElement *pageList = [document.root firstChildNamed:@"pageList"];
    if (pageList) {
        result[@"page-list"] = [self linksFromNavPoints:[pageList childrenNamed:@"pageTarget"] href:href];
    }
    return result;
}

+ (NSArray<RDLink *> *)linksFromNavPoints:(NSArray<RDXMLElement *> *)points href:(NSString *)baseHREF {
    NSMutableArray<RDLink *> *links = [NSMutableArray array];
    for (RDXMLElement *point in points) {
        NSString *title = [[point firstChildNamed:@"navLabel"] firstChildNamed:@"text"].trimmedText;
        NSString *src = [[[point firstChildNamed:@"content"] attributeForName:@"src"] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        NSArray<RDLink *> *children = [self linksFromNavPoints:[point childrenNamed:@"navPoint"] href:baseHREF];
        if (src.length == 0 && children.count == 0) {
            continue;
        }
        NSString *href = src.length > 0 ? [RDHREF normalizeHREF:src relativeTo:baseHREF] : @"#";
        RDLink *link = [RDLink linkWithHREF:href type:nil title:title.length > 0 ? title : nil rels:nil];
        link.children = children;
        [links addObject:link];
    }
    return links;
}

@end
