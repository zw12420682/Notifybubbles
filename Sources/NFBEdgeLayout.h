#import <Foundation/Foundation.h>
// Partition without losing unread notifications. Apply the four-app budget
// separately to the background container, never to the external unread list.
static inline NSArray<NSArray<NSString *> *> *NFBEdgeGroups(NSArray<NSString *> *apps,
        NSArray<NSString *> *recent, NSUInteger (^unread)(NSString *)) {
    NSMutableOrderedSet<NSString *> *ordered = [NSMutableOrderedSet orderedSet];
    for (NSString *app in recent) if ([apps containsObject:app]) [ordered addObject:app];
    [ordered addObjectsFromArray:apps];
    NSMutableArray *readApps = [NSMutableArray array];
    NSMutableArray *unreadApps = [NSMutableArray array];
    for (NSString *app in ordered) {
        [(unread(app) ? unreadApps : readApps) addObject:app];
    }
    return @[readApps, unreadApps];
}

// Membership follows recency, but surviving icons keep their visual order.
// Exclusions are applied before the four-item budget (favorites/unread are elsewhere).
static inline NSArray<NSString *> *NFBRecentFour(NSArray<NSString *> *apps,
        NSArray<NSString *> *recent, NSArray<NSString *> *previous, NSString *active,
        NSArray<NSString *> *excluded) {
    NSMutableOrderedSet<NSString *> *eligible = [NSMutableOrderedSet orderedSetWithArray:apps];
    [eligible removeObjectsInArray:excluded];
    NSMutableOrderedSet<NSString *> *ranked = [NSMutableOrderedSet orderedSet];
    for (NSString *app in recent) if ([eligible containsObject:app]) [ranked addObject:app];
    [ranked addObjectsFromArray:eligible.array];
    NSMutableArray<NSString *> *chosen = [[ranked.array subarrayWithRange:NSMakeRange(0, MIN(4, ranked.count))] mutableCopy];
    if (active.length && [eligible containsObject:active] && ![chosen containsObject:active]) {
        if (chosen.count == 4) [chosen removeLastObject];
        [chosen addObject:active];
    }
    NSMutableOrderedSet<NSString *> *stable = [NSMutableOrderedSet orderedSet];
    for (NSString *app in previous) if ([chosen containsObject:app]) [stable addObject:app];
    [stable addObjectsFromArray:chosen];
    return stable.array;
}

// Keep a full stable edge order even when the visible list is filtered by unread.
static inline NSArray<NSString *> *NFBStableApps(NSArray<NSString *> *apps,
        NSArray<NSString *> *recent, NSArray<NSString *> *previous) {
    NSMutableOrderedSet<NSString *> *result = [NSMutableOrderedSet orderedSet];
    for (NSString *app in previous) if ([apps containsObject:app]) [result addObject:app];
    for (NSString *app in recent) if ([apps containsObject:app]) [result addObject:app];
    [result addObjectsFromArray:apps];
    return result.array;
}
static inline NSArray<NSString *> *NFBVisibleEdgeApps(NSArray<NSString *> *ordered,
        BOOL collapsed, NSUInteger (^unread)(NSString *)) {
    if (!collapsed) return ordered;
    NSMutableArray<NSString *> *visible = [NSMutableArray array];
    for (NSString *app in ordered) if (unread(app) > 0) [visible addObject:app];
    return visible;
}
static inline NSArray<NSString *> *NFBRecentBackgroundThreeIncludingFavorites(NSArray<NSString *> *apps,
        NSArray<NSString *> *recent, NSArray<NSString *> *favorites, BOOL includeFavorites);
static inline NSArray<NSString *> *NFBRecentBackgroundThree(NSArray<NSString *> *apps,
        NSArray<NSString *> *recent, NSArray<NSString *> *favorites) {
    return NFBRecentBackgroundThreeIncludingFavorites(apps, recent, favorites, NO);
}

// `includeFavorites` keeps favorite apps in the group. The collapsed edge column
// hides the favorites rail, so its members would otherwise vanish entirely; there
// they join as ordinary background apps (membership still deduplicates).
static inline NSArray<NSString *> *NFBRecentBackgroundThreeIncludingFavorites(NSArray<NSString *> *apps,
        NSArray<NSString *> *recent, NSArray<NSString *> *favorites, BOOL includeFavorites) {
    NSMutableOrderedSet<NSString *> *ranked = [NSMutableOrderedSet orderedSet];
    for (NSString *app in recent)
        if ([apps containsObject:app] && (includeFavorites || ![favorites containsObject:app])) [ranked addObject:app];
    return [ranked.array subarrayWithRange:NSMakeRange(0, MIN((NSUInteger)3, ranked.count))];
}

// Foreground fullscreen icon has a dedicated row, regardless of unread state.
static inline NSArray<NSString *> *NFBVisibleEdgeAppsExcludingFullscreen(NSArray<NSString *> *ordered,
        NSString *fullscreen, BOOL collapsed, NSUInteger (^unread)(NSString *)) {
    NSMutableArray<NSString *> *eligible = [ordered mutableCopy];
    if (fullscreen.length) [eligible removeObject:fullscreen];
    return NFBVisibleEdgeApps(eligible, collapsed, unread);
}

// Bottom-first storage: the last entry is the top of the visual list.
// System order determines membership, not the placement of surviving icons.
static inline NSArray<NSString *> *NFBStableBackground96(NSArray<NSString *> *live,
        NSArray<NSString *> *prior, NSString *focus, NSArray<NSString *> *visible) {
    if (!live.count) return @[];
    // Prior is the immutable, already deduplicated order from the previous pass.
    BOOL promote=focus.length && ![visible containsObject:focus] && [live containsObject:focus];
    if (!promote && [prior isEqualToArray:live]) return prior;
    NSSet *allowed=[NSSet setWithArray:live];
    if (!promote && prior.count==allowed.count && [allowed isEqualToSet:[NSSet setWithArray:prior]]) return prior;
    NSMutableOrderedSet *rows=[NSMutableOrderedSet orderedSetWithArray:prior ?: @[]];
    [rows intersectSet:allowed];
    [rows addObjectsFromArray:live];
    if (promote) {
        // Keep the previously visible neighbours behind the promoted app,
        // including when the user has scrolled away from the first page.
        for (NSString *app in visible) if ([allowed containsObject:app]) {
            [rows removeObject:app];[rows addObject:app];
        }
        [rows removeObject:focus];[rows addObject:focus];
    }
    return rows.array;
}
