#pragma once
#import <Foundation/Foundation.h>
static inline NSArray<NSString *> *NFBDeckExchange(NSArray<NSString *> *rows,NSString *old,NSString *current) {
    if (!old.length || !current.length || [old isEqual:current]) return rows ?: @[];
    NSMutableArray *result=[(rows ?: @[]) mutableCopy];
    [result removeObject:old];NSUInteger index=[result indexOfObject:current];
    if (index!=NSNotFound) result[index]=old; else [result addObject:old];
    return result;
}
