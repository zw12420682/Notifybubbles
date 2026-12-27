#pragma once
#import <Foundation/Foundation.h>
static inline NSArray<NSString *> *NFBDeckExchange(NSArray<NSString *> *rows,NSString *old,NSString *current) {
    if (!old.length || !current.length || [old isEqual:current]) return rows ?: @[];
    NSMutableArray *result=[(rows ?: @[]) mutableCopy];
    [result removeObject:old];NSUInteger index=[result indexOfObject:current];
    if (index!=NSNotFound) result[index]=old; else [result addObject:old];
    return result;
}

static inline NSArray<NSString *> *NFBMiniRecent99(NSArray<NSString *> *apps,NSString *main,NSSet *closing,NSSet *dismissed) {
    NSMutableOrderedSet *result=[NSMutableOrderedSet orderedSet];
    for (NSString *app in apps.reverseObjectEnumerator) {
        if (!app.length || [app isEqual:main] || [app isEqual:@"com.apple.springboard"] || [closing containsObject:app] || [dismissed containsObject:app]) continue;
        [result addObject:app];if (result.count==3) break;
    }
    return result.array;
}
