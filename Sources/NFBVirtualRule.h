#pragma once
#import <Foundation/Foundation.h>
static inline NSString *NFBExclusionLabel(id list,NSString *app) {
    if (!app.length || !list) return @"unknown";
    if ([list isKindOfClass:NSArray.class]) {
        for (id key in list) if (![key isKindOfClass:NSString.class]) return @"unknown";
        return [list containsObject:app] ? @"yes" : @"no";
    }
    if ([list isKindOfClass:NSDictionary.class]) {
        id flag=[list objectForKey:app];
        if ([flag isKindOfClass:NSNumber.class]) return [flag boolValue]?@"yes":@"no";
    }
    return @"unknown";
}
