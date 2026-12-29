#pragma once
#import <Foundation/Foundation.h>
static inline NSArray<NSString *> *NFBDeckExchange(NSArray<NSString *> *rows,NSString *old,NSString *current) {
    if (!old.length || !current.length || [old isEqual:current]) return rows ?: @[];
    NSMutableArray *result=[(rows ?: @[]) mutableCopy];
    [result removeObject:old];NSUInteger index=[result indexOfObject:current];
    if (index!=NSNotFound) result[index]=old; else [result addObject:old];
    return result;
}

static inline NSArray<NSString *> *NFBRecentMiniCandidates(NSArray<NSString *> *apps,NSString *main,NSSet *closing,NSSet *dismissed) {
    NSMutableOrderedSet *result=[NSMutableOrderedSet orderedSet];
    for (NSString *app in apps.reverseObjectEnumerator) {
        if (!app.length || [app isEqual:main] || [app isEqual:@"com.apple.springboard"] || [closing containsObject:app] || [dismissed containsObject:app]) continue;
        [result addObject:app];if (result.count==3) break;
    }
    return result.array;
}

// Only a real slot may exchange. Non-slot launches must not append a fourth app.
static inline NSArray<NSString *> *NFBMiniExchangeOrRemove(NSArray<NSString *> *slots,NSString *next,NSString *oldMini) {
    if (!next.length || ![slots containsObject:next]) return slots;
    if (oldMini.length && ![oldMini isEqual:next]) return NFBDeckExchange(slots,oldMini,next);
    NSMutableArray *left=[slots mutableCopy];[left removeObject:next];return left;
}

static inline NSArray<NSString *> *NFBMiniPlace(NSArray<NSString *> *slots, NSString *next, NSString *old) {
    if (next.length && [slots containsObject:next]) return NFBMiniExchangeOrRemove(slots,next,old);
    if (old.length && ![old isEqual:next] && ![slots containsObject:old] && slots.count<3) return [slots arrayByAddingObject:old];
    return slots;
}

static inline NSNumber *NFBMiniFreeSlot(NSArray<NSNumber *> *used, NSNumber *preferred) {
    if (preferred && preferred.unsignedIntegerValue<3 && ![used containsObject:preferred]) return preferred;
    for (NSUInteger i=0;i<3;i++) if (![used containsObject:@(i)]) return @(i);
    return nil;
}

static inline BOOL NFBMiniFrontEligible(BOOL home, NSString *front,NSString *lower) {
    return !home && lower.length && front.length && ![front isEqual:lower] && ![front isEqual:@"com.apple.springboard"];
}
