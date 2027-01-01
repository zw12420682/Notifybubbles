#import "NFBVirtualRule.h"
#import "NFBDeckOrder.h"
#import "NFBBackgroundCleanup.h"
#import "NFBWindowKind.h"
#import "NFBRightEdgeAction.h"
#import "NFBContainerLayout.h"
#import "NFBEdgeLayout.h"
#import "NFBSplitClosePolicy.h"
#import "NFBStorageLayout.h"
#import <Foundation/Foundation.h>
#import "NFBStore.h"
#import "NFBGeometry.h"
#include <stdlib.h>
@interface TestRequest : NSObject
@property(nonatomic, strong) NSDate *timestamp;
@end
@implementation TestRequest
@end
@interface TestEdgeClose : NSObject
@property(nonatomic) NSUInteger calls;
@property(nonatomic, strong) id received;
- (void)handleBottomSingleTap:(id)tap;
@end
@implementation TestEdgeClose
- (void)handleBottomSingleTap:(id)tap { self.calls++; self.received = tap; }
@end
@interface TestEdgeWrong : NSObject
- (BOOL)handleBottomSingleTap:(id)tap;
@end
@implementation TestEdgeWrong
- (BOOL)handleBottomSingleTap:(__unused id)tap { return YES; }
@end
static TestRequest *Request(double time) {
    TestRequest *r = [TestRequest new]; r.timestamp = [NSDate dateWithTimeIntervalSince1970:time]; return r;
}
static void Check(BOOL value, NSString *message) {
    if (!value) { NSLog(@"FAIL: %@", message); exit(1); }
}
int main(void) {
    @autoreleasepool {
        NSArray *cleanup = NFBBackgroundCleanupTargets(
            @[@"front", @"split", @"offscreen", @"other", @"offscreen", @"com.apple.springboard"],
            @[@"front", @"pluginOnly", @"__notifybubbles.clearall__"], @"front", @"split");
        Check([cleanup isEqualToArray:@[@"offscreen", @"other", @"pluginOnly"]],
              @"Batch cleanup includes offscreen switcher apps and protects both visible apps");
        Check(NFBBackgroundCleanupTargets(@[@"front", @"split"], nil, @"front", @"split").count == 0,
              @"Only protected apps means no termination targets");
        Check([NFBBackgroundCleanupTargets(nil, @[@"offline"], nil, nil) isEqualToArray:@[@"offline"]],
              @"Unavailable switcher preserves the plugin fallback without crashing");

        NFBStore *revisionStore = [NFBStore new];
        id revisionDestination = [NSObject new];
        Check([revisionStore putApp:@"revision" notification:@"same" request:Request(1) destination:revisionDestination], @"First revision inserted");
        Check([revisionStore putApp:@"revision" notification:@"same" request:Request(2) destination:revisionDestination], @"New revision replaces old");
        [revisionStore removeApp:@"revision" notification:@"same" revision:NFBRevisionForRequest(Request(1))];
        Check([revisionStore countForApp:@"revision"] == 1, @"Late withdrawal preserves newer same-ID notification");
        [revisionStore removeApp:@"revision" notification:@"same" revision:NFBRevisionForRequest(Request(2))];
        Check(revisionStore.count == 0 && [revisionStore countForApp:@"revision"] == 0, @"Matching withdrawal removes index and global record");
        for (int index = 0; index < 600; index++) [revisionStore putApp:@"bulk" notification:[NSString stringWithFormat:@"%d", index] request:Request(index) destination:revisionDestination];
        Check(revisionStore.count == 512 && [revisionStore countForApp:@"bulk"] == 512, @"Trim updates both indexes");
        [revisionStore removeApp:@"bulk"]; Check(revisionStore.count == 0 && [revisionStore countForApp:@"bulk"] == 0, @"App clear updates both indexes");
        // Clearing unread (long press on the expanded control) must drop the
        // records the badge counts without touching the bubble order or the
        // background apps pinned by the switcher. The identity-keyed -clear
        // removes both, which is what made the expanded list empty out.
        NFBStore *unreadStore = [NFBStore new];
        id unreadDestination = [NSObject new];
        [unreadStore pinApp:@"home"];
        [unreadStore putApp:@"chat" notification:@"c1" request:Request(10) destination:unreadDestination];
        [unreadStore putApp:@"mail" notification:@"m1" request:Request(11) destination:unreadDestination];
        [unreadStore putApp:@"mail" notification:@"m2" request:Request(12) destination:unreadDestination];
        [unreadStore putApp:@"video" notification:@"v1" request:Request(13) destination:unreadDestination];
        [unreadStore pinApp:@"calendar"];
        NSArray *orderBefore = unreadStore.appIDs;
        Check(unreadStore.count == 4 && [unreadStore countForApp:@"mail"] == 2, @"Unread records queued before the clear");
        [unreadStore clearUnreadRecords];
        Check(unreadStore.count == 0, @"Clearing unread drops every record");
        Check([unreadStore countForApp:@"chat"] == 0 && [unreadStore countForApp:@"mail"] == 0 &&
              [unreadStore countForApp:@"video"] == 0, @"Per-app counts follow the global count to zero");
        Check([unreadStore.appIDs isEqualToArray:orderBefore], @"Clearing unread keeps every bubble identity and its order");
        Check([unreadStore.appIDs isEqualToArray:(@[@"home", @"chat", @"mail", @"video", @"calendar"])],
              @"Background apps and pins survive the clear in their original order");
        Check([unreadStore latestForApp:@"mail"] == nil, @"No latest record remains after the clear");
        // A notification withdrawn after the clear must stay gone: the clear
        // marks records consumed exactly like an app open does.
        [unreadStore removeApp:@"chat" notification:@"c1" revision:NFBRevisionForRequest(Request(10))];
        Check([unreadStore putApp:@"chat" notification:@"c1" request:Request(10) destination:unreadDestination] == NO,
              @"A cleared record cannot be re-added by a late duplicate");
        Check([unreadStore putApp:@"chat" notification:@"c9" request:Request(20) destination:unreadDestination] &&
              unreadStore.count == 1 && [unreadStore countForApp:@"chat"] == 1,
              @"A genuinely new notification after the clear is accepted and not duplicated in the order");
        Check([unreadStore.appIDs isEqualToArray:orderBefore], @"Re-adding an app does not move it in the bubble order");
        // Closing an app afterwards still removes only that identity.
        [unreadStore closeApp:@"chat"];
        Check([unreadStore.appIDs isEqual:(@[@"home", @"mail", @"video", @"calendar"])] && unreadStore.count == 0,
              @"closeApp still removes the bubble identity after a clear");
        [unreadStore clear];
        Check(unreadStore.appIDs.count == 0, @"-clear still removes every identity (unchanged)");
        NSArray *overlapBackground = NFBRecentFour(@[@"mail", @"chat", @"video", @"maps", @"fifth"],
            @[@"mail", @"chat", @"video", @"maps", @"fifth"], @[], @"chat", @[]);
        Check([overlapBackground isEqual:@[@"mail", @"chat", @"video", @"maps"]],
            @"Background four keeps favorite/unread apps when no exclusions are requested");

        Check(NFBExpandedWindowKind(0, 0, 1, 1) == 1, @"Expanded portrait is eligible");
        Check(NFBExpandedWindowKind(0, 0, 3, 1) == 2 && NFBExpandedWindowKind(0, 0, 1, 4) == 2,
            @"Landscape scene or container takes landscape precedence");
        Check(NFBExpandedWindowKind(1, 0, 3, 3) == 0 && NFBExpandedWindowKind(0, 1, 1, 1) == 0,
            @"Mini and transitioning windows have no action button");
        Check(NFBExpandedWindowKind(-1, 0, 1, 1) == 0 && NFBExpandedWindowKind(0, 0, 0, 1) == 0,
            @"Unknown window state is ineligible");
        NSArray *edgeApps = @[@"a", @"b", @"c", @"d", @"e"];
        NSArray *recent = @[@"gone", @"e", @"b", @"a"];
        NSArray *groups = NFBEdgeGroups(edgeApps, recent, ^NSUInteger(NSString *app) {
            return [app isEqual:@"b"] ? 2 : 0;
        });
        Check([groups[0] isEqual:@[@"e", @"a", @"c", @"d"]], @"Unread recent app leaves rail; fourth app is retained for scrolling");
        Check([groups[1] isEqual:@[@"b"]], @"Unread app appears only outside rail");
        groups = NFBEdgeGroups(edgeApps, recent, ^NSUInteger(__unused NSString *app) { return 0; });
        Check([groups[0] isEqual:@[@"e", @"b", @"a", @"c", @"d"]] && [groups[1] count] == 0,
            @"Consumed unread returns to its recent-use position without duplicates");
        groups = NFBEdgeGroups(edgeApps, recent, ^NSUInteger(__unused NSString *app) { return 1; });
        Check([groups[0] count] == 0 && [groups[1] count] == 5, @"All unread remains reachable with empty rail");
        groups = NFBEdgeGroups(@[], recent, ^NSUInteger(__unused NSString *app) { return 0; });
        Check([groups[0] count] == 0 && [groups[1] count] == 0, @"Removed apps do not survive through recent history");
        NFBStore *s = [NFBStore new]; id destination = [NSObject new];
        [s pinApp:@"switcherOnly"];
        Check(s.count == 0 && ![s latestForApp:@"switcherOnly"], @"Switcher card pins app without fabricating unread messages");
        [s putApp:@"chat" notification:@"new" request:Request(300) destination:destination];
        [s putApp:@"mail" notification:@"1" request:Request(250) destination:destination];
        [s putApp:@"chat" notification:@"old" request:Request(100) destination:destination];
        Check([s.appIDs isEqual:@[@"switcherOnly", @"chat", @"mail"]], @"New app stacks above the existing bubbles, keeping the first one in place");
        Check([[s latestForApp:@"chat"].notificationID isEqual:@"new"], @"Queue sorts by notification timestamp, not delivery timing");
        Check([s countForApp:@"chat"] == 2 && [s countForApp:@"mail"] == 1 && [s countForApp:@"switcherOnly"] == 0, @"Badge count reflects only unread notifications, not pins");
        Check(![s putApp:@"chat" notification:@"new" request:Request(300) destination:destination] && s.count == 3, @"Duplicate system delivery is not a second notification");
        [s promoteApp:@"mail"];
        Check([s.appIDs.firstObject isEqual:@"mail"] && s.count == 3, @"Foreground promotion preserves unread queues");
        [s promoteApp:@"notPinned"];
        Check(![s.appIDs containsObject:@"notPinned"], @"Promotion cannot recreate a dismissed icon");
        [s promoteApp:@"chat"];
        NFBRecord *new = [s latestForApp:@"chat"];
        [s consumeRecord:new];
        Check([[s latestForApp:@"chat"].notificationID isEqual:@"old"], @"Second tap selects older message");
        Check([s latestForApp:@"mail"] != nil, @"Other app unread queue unchanged");
        Check(![s putApp:@"chat" notification:@"new" request:Request(300) destination:destination], @"Consumed duplicate cannot reenter queue");
        [s consumeRecord:[s latestForApp:@"chat"]];
        Check(![s latestForApp:@"chat"] && [s.appIDs containsObject:@"chat"], @"Empty queue keeps icon and selects ordinary launch");
        Check([s countForApp:@"chat"] == 0, @"Opening the app consumes the badge count");
        Check([s putApp:@"chat" notification:@"new" request:Request(400) destination:destination], @"Reused identifier with a new timestamp is a new message");
        NFBRecord *revision = [s latestForApp:@"chat"];
        [s putApp:@"chat" notification:@"new" request:Request(500) destination:destination];
        [s consumeRecord:revision];
        Check([s latestForApp:@"chat"].timestamp.timeIntervalSince1970 == 500, @"Completing old action cannot delete a newer revision");
        [s removeApp:@"chat" notification:@"new"];
        Check(![s latestForApp:@"chat"] && [s.appIDs containsObject:@"chat"], @"System withdrawal preserves pinned icon");
        [s closeApp:@"chat"];
        Check(![s.appIDs containsObject:@"chat"] && [s latestForApp:@"mail"], @"Closing one card leaves other cards intact");
        [s clear]; Check(s.count == 0 && s.appIDs.count == 0, @"Clear removes all queues and pins");
        for (NSUInteger i=0; i<600; i++)
            [s putApp:@"chat" notification:[NSString stringWithFormat:@"n%lu", (unsigned long)i] request:Request(i) destination:destination];
        Check(s.count == 512, @"Queue memory bounded");
        for (int d=32; d<=80; d++) {
            double left=390-(d+14)+7+NFBRetraction(d);
            Check(fabs(390-left-d/2.0)<0.001, @"Half visible for all sizes");
        }
        Check(NFBPosition(-5) == 0 && NFBPosition(5) == 1 && NFBPosition(NAN) == 0.7, @"Position clamping");
        Check(NFBRowCenter(3, 0, 66, 62) == 163 && NFBRowCenter(3, 2, 66, 62) == 31, @"First icon is lowest");
        NSUInteger hidden = 0;
        NSArray *folded = NFBFoldedRows(@[@"read1", @"read2", @"new"], @"tray", ^NSUInteger(NSString *app) {
            return [app isEqual:@"new"] ? 1 : 0;
        }, &hidden);
        Check([folded isEqual:@[@"tray", @"new"]] && hidden == 2, @"Read apps occupy one tray row; unread immediately adjacent");
        folded = NFBFoldedRows(@[@"a", @"b"], @"tray", ^NSUInteger(__unused NSString *app) { return 0; }, &hidden);
        Check([folded isEqual:@[@"tray"]] && hidden == 2, @"All read apps form one row");
        folded = NFBFoldedRows(@[@"a", @"b"], @"tray", ^NSUInteger(__unused NSString *app) { return 1; }, &hidden);
        Check([folded isEqual:@[@"a", @"b"]] && hidden == 0, @"Unread-only list preserves order without empty tray");
        folded = NFBFoldedRowsKeeping(@[@"recent1", @"old", @"recent2", @"unread"], @"tray",
            [NSSet setWithArray:@[@"recent1", @"recent2"]], ^NSUInteger(NSString *app) {
                return [app isEqual:@"unread"] ? 1 : 0;
            }, &hidden);
        Check([folded isEqual:@[@"tray", @"recent1", @"recent2", @"unread"]] && hidden == 1,
              @"Two recently used apps and unread survive folding; only old read app is stored");
        Check(NFBShouldClosePreviousSplit(0, 0, 1, 1), @"Expanded portrait can close");
        Check(!NFBShouldClosePreviousSplit(1, 0, 1, 1), @"Corner mini portrait survives app switch");
        Check(!NFBShouldClosePreviousSplit(0, 1, 1, 1), @"Mini transition survives app switch");
        Check(!NFBShouldClosePreviousSplit(0, 0, 3, 1) && !NFBShouldClosePreviousSplit(0, 0, 1, 4), @"Landscape scene or container survives");
        Check(!NFBShouldClosePreviousSplit(-1, 0, 1, 1) && !NFBShouldClosePreviousSplit(0, -1, 1, 1) && !NFBShouldClosePreviousSplit(0, 0, 0, 1), @"Unknown state is preserved");
        NFBContainerHeights fit = NFBFitContainers(1000, 62, 57, 8, 12);
        Check(fit.favorites == 461 && fit.regular == 176 && fit.gap == 9, @"Favorites expand and background shows three rows");
        fit = NFBFitContainers(160, 62, 57, 0, 12);
        Check(fit.favorites == 0 && fit.gap == 0 && fit.regular == 160, @"No favorites leaves all room for regular icons");
        fit = NFBFitContainers(300, 62, 57, 1, 12);
        Check(fit.favorites == 62 && fit.regular == 176, @"Short favorites list gives remaining room to main rail");
        for (NSUInteger count = 0; count < 12; count++) for (int room = 0; room < 600; room += 13) {
            fit = NFBFitContainers(room, 62, 57, count, 12);
            Check(fit.favorites >= 0 && fit.regular >= 0 && fit.favorites + fit.regular + fit.gap <= room + 0.001,
                @"Keyboard-constrained rails never exceed available height");
        }
        NSArray *edgeOrder = NFBStableApps(@[@"a", @"b", @"c", @"d"], @[@"d", @"c"], @[@"b", @"a"]);
        Check([edgeOrder isEqual:@[@"b", @"a", @"d", @"c"]], @"Full edge order remains stable");
        NSMutableSet *unreadSet = [NSMutableSet setWithObject:@"c"];
        NSUInteger (^countUnread)(NSString *) = ^NSUInteger(NSString *app) { return [unreadSet containsObject:app] ? 1 : 0; };
        Check([NFBVisibleEdgeApps(edgeOrder, YES, countUnread) isEqual:@[@"c"]], @"Collapsed rail retains unread app");
        [unreadSet addObject:@"a"];
        Check([NFBVisibleEdgeApps(edgeOrder, YES, countUnread) isEqual:@[@"a", @"c"]], @"New unread emerges without expanding read apps");
        [unreadSet removeObject:@"c"];
        Check([NFBVisibleEdgeApps(edgeOrder, YES, countUnread) isEqual:@[@"a"]], @"Consumed unread folds again");
        Check([NFBVisibleEdgeAppsExcludingFullscreen(edgeOrder, @"a", YES, countUnread) count] == 0, @"Fullscreen unread icon is not duplicated in collapsed rail");
        Check([NFBVisibleEdgeAppsExcludingFullscreen(edgeOrder, @"a", NO, countUnread) isEqual:@[@"b", @"d", @"c"]], @"Fullscreen app excluded while all background apps expand");
        Check([NFBVisibleEdgeAppsExcludingFullscreen(edgeOrder, nil, YES, countUnread) isEqual:@[@"a"]], @"Leaving fullscreen restores unread icon to container");
        Check([NFBVisibleEdgeApps(edgeOrder, NO, countUnread) isEqual:edgeOrder], @"Expand restores all apps and their order");
        Check([NFBRecentBackgroundThree(edgeOrder, @[@"c", @"b", @"d", @"a"], @[@"c"]) isEqual:@[@"b", @"d", @"a"]], @"Split picks three recent non-favorites");
        Check([NFBRecentBackgroundThree(edgeOrder, @[@"a", @"c", @"b", @"d"], @[@"c"]) isEqual:@[@"a", @"b", @"d"]], @"Recency changes the three members");
        Check(NFBRecentBackgroundThree(edgeOrder, @[@"removed"], @[]).count == 0, @"Stale switcher history cannot create icons");
        NSMutableOrderedSet *edgeGroup = [NSMutableOrderedSet orderedSetWithArray:@[@"a", @"b"]];
        [edgeGroup addObjectsFromArray:NFBRecentBackgroundThree(edgeOrder, @[@"c", @"b", @"d", @"a"], @[@"c"])];
        Check([edgeGroup.array isEqual:@[@"a", @"b", @"d"]], @"Unread plus existing background group keeps read apps and deduplicates unread apps");
        NSMutableOrderedSet *noUnreadGroup = [NSMutableOrderedSet orderedSet];
        [noUnreadGroup addObjectsFromArray:NFBRecentBackgroundThree(edgeOrder, @[@"c", @"b", @"d", @"a"], @[@"c"])];
        Check([noUnreadGroup.array isEqual:@[@"b", @"d", @"a"]], @"No unread still keeps the existing background group without an extra fullscreen row");
        // A second message for an already-pinned app must not add it to the fixed
        // list again: appIDs feeds rail membership, so a duplicate pin showed the
        // same icon twice with the same badge.
        NFBStore *duplicateStore = [NFBStore new];
        id duplicateDestination = [NSObject new];
        Check([duplicateStore putApp:@"same" notification:@"n1" request:Request(30) destination:duplicateDestination],
              @"First message pins and queues the app");
        Check([duplicateStore putApp:@"same" notification:@"n2" request:Request(31) destination:duplicateDestination],
              @"Second message is queued");
        Check(duplicateStore.appIDs.count == 1 && [duplicateStore.appIDs.firstObject isEqual:@"same"],
              @"New message for a pinned app keeps exactly one entry");
        [duplicateStore pinApp:@"same"];
        Check(duplicateStore.appIDs.count == 1, @"Re-pinning an existing app does not duplicate it");
        Check([duplicateStore countForApp:@"same"] == 2, @"Both messages still count for that one entry");
        // The collapsed column hides the favorites rail, so favorites must still
        // be reachable there; split/expanded keep excluding them.
        Check([NFBRecentBackgroundThreeIncludingFavorites(edgeOrder, @[@"c", @"b", @"d", @"a"], @[@"c"], YES)
               isEqual:@[@"c", @"b", @"d"]], @"Collapsed background group keeps favorite apps");
        Check([NFBRecentBackgroundThreeIncludingFavorites(edgeOrder, @[@"c", @"b", @"d", @"a"], @[@"c"], NO)
               isEqual:@[@"b", @"d", @"a"]], @"Split/expanded background group still excludes favorites");
        Check([NFBRecentBackgroundThree(edgeOrder, @[@"c", @"b", @"d", @"a"], @[@"c"]) isEqual:@[@"b", @"d", @"a"]],
              @"The original helper keeps its existing behaviour");
        NSArray *recent99=NFBRecentMiniCandidates(@[@"older",@"a",@"b",@"b",@"c",@"active",@"closed",@"com.apple.springboard"],@"active",[NSSet setWithObject:@"closed"],nil);
        Check([recent99 isEqual:@[@"c",@"b",@"a"]],@"three latest unique apps excluding main and desktop");
        Check([NFBDeckExchange(recent99,@"active",@"b") isEqual:@[@"c",@"active",@"a"]],@"native middle swap");
        Check(NFBRecentMiniCandidates(@[@"one",@"two"],@"two",nil,nil).count==1,@"never pad missing minis");
        Check([NFBMiniExchangeOrRemove(recent99,@"calendar",nil) isEqual:recent99],@"external lower change must keep all mini slots");
        NSArray *round100=NFBMiniExchangeOrRemove(recent99,@"b",@"active");
        Check([NFBMiniExchangeOrRemove(round100,@"active",@"b") isEqual:recent99],@"repeat swap returns same slots");
        Check([NFBMiniExchangeOrRemove(recent99,@"b",nil) isEqual:@[@"c",@"a"]],@"vacant lower never reinserts closed app");
        Check([NFBMiniExchangeOrRemove(recent99,@"external",@"old") count]==3,@"no fourth slot");
        Check([NFBMiniPlace(@[],nil,@"A") isEqual:@[@"A"]],@"first swipe stores A");
        Check([NFBMiniPlace(@[@"A"],@"C",@"B") isEqual:@[@"A",@"B"]],@"right rail parks previous");
        Check([NFBMiniPlace(@[@"A",@"B",@"C"],@"B",@"D") isEqual:@[@"A",@"D",@"C"]],@"exchange middle");
        Check([NFBMiniPlace(@[@"A",@"B"],@"A",nil) isEqual:@[@"B"]],@"vacant lower");
        Check([NFBMiniPlace(@[@"A",@"B",@"C"],nil,@"D") count]==3,@"never exceed capacity");
        Check(NFBMiniFrontEligible(NO,@"wechat",@"qq"),@"front above unchanged lower");
        Check(!NFBMiniFrontEligible(YES,@"stale",@"qq") && !NFBMiniFrontEligible(NO,@"qq",@"qq"),@"home or same app never opens");
        Check(!NFBMiniFrontEligible(NO,@"com.apple.springboard",@"qq") && !NFBMiniFrontEligible(NO,nil,@"qq"),@"unknown and desktop excluded");
        Check([NFBMiniFreeSlot(@[@0,@2],nil) isEqual:@1],@"fill middle without moving right");
        Check([NFBMiniFreeSlot(@[@1],@2) isEqual:@2],@"exchange preserves tapped slot even with a gap");
        Check([NFBMiniFreeSlot(@[@1,@2],nil) isEqual:@0],@"fill left vacancy");
        Check(!NFBMiniFreeSlot(@[@0,@1,@2],nil),@"never overwrite a full slot");
        NSArray *surviving=NFBMiniExchangeOrRemove(@[@"A",@"B",@"C"],@"B",nil);
        Check([NFBMiniFreeSlot(@[@0,@2],@1) isEqual:@1],@"restore exact middle vacancy");
        Check([NFBMiniPlace(surviving,nil,@"B") isEqual:@[@"A",@"C",@"B"]],@"rollback restores membership without duplicate");
        Check([NFBExclusionLabel(@[@"a"],@"a") isEqual:@"yes"],@"excluded app");
        Check([NFBExclusionLabel(@[@"a"],@"b") isEqual:@"no"],@"independent app rule");
        Check([NFBExclusionLabel(nil,@"a") isEqual:@"unknown"],@"absent preference does not imply a rule");
        Check([NFBExclusionLabel(@[@1],@"a") isEqual:@"unknown"],@"reject mismatched storage");
        Check([NFBExclusionLabel(@{@"a":@NO},@"a") isEqual:@"no"],@"explicit dictionary value");
        NSArray *slots98=@[@"wechat",@"settings",@"shop",@"music"];
        NSArray *after98=NFBDeckExchange(slots98,@"news",@"settings");
        Check([after98 isEqual:@[@"wechat",@"news",@"shop",@"music"]],@"swap into exact tapped slot");
        Check([NFBDeckExchange(after98,@"settings",@"news") isEqual:slots98],@"round trip keeps neighbours");
        Check([NFBDeckExchange(slots98,@"news",@"news") isEqual:slots98],@"unconfirmed unchanged app keeps all cards");
        Check([NFBDeckExchange(slots98,@"news",@"external").lastObject isEqual:@"news"],@"external switches preserve previous pane");
        NSArray *sixApps = @[@"a", @"b", @"c", @"d", @"e", @"f"];
        NSArray *visible96=@[@"c",@"d",@"e",@"f"];
        for (NSString *item in visible96) {
            NSMutableArray *sys96=[sixApps mutableCopy];[sys96 removeObject:item];[sys96 addObject:item];
            Check([NFBStableBackground(sys96,sixApps,item,visible96) isEqual:sixApps],@"visible slot stays fixed after system reorder");
        }
        Check(NFBStableBackground(sixApps,sixApps,nil,@[])==sixApps,@"reuse unchanged background order");
        Check(NFBStableBackground(sixApps.reverseObjectEnumerator.allObjects,sixApps,@"c",visible96)==sixApps,@"ignore reordered system history for visible icon");
        NSArray *promoted96=NFBStableBackground(sixApps,sixApps,@"a",visible96);
        Check([promoted96 isEqual:@[@"b",@"c",@"d",@"e",@"f",@"a"]],@"offscreen app becomes first");
        Check([NFBStableBackground(sixApps,promoted96,nil,@[]) isEqual:promoted96],@"late system refresh cannot undo order");
        NSArray *scrolled96=@[@"a",@"b",@"c",@"d"];
        Check([NFBStableBackground(sixApps,sixApps,@"a",scrolled96) isEqual:sixApps],@"manual viewport counts");
        Check([NFBStableBackground(sixApps,sixApps,@"f",scrolled96) isEqual:@[@"e",@"a",@"b",@"c",@"d",@"f"]],@"offscreen after scroll retains neighbours");
        Check([NFBStableBackground(@[@"b",@"c",@"b"],sixApps,@"a",visible96) isEqual:@[@"b",@"c"]],@"removed apps never return");
        Check([NFBStableBackground([sixApps arrayByAddingObject:@"g"],sixApps,@"g",visible96).lastObject isEqual:@"g"],@"new app first");
        NSArray *four = NFBRecentFour(sixApps, sixApps, @[], @"b", @[]);
        Check([four isEqual:@[@"a", @"b", @"c", @"d"]], @"Only four actual members, not merely four visible rows");
        NSArray *next = NFBRecentFour(sixApps, @[@"d", @"a", @"b", @"c"], four, @"d", @[]);
        Check([next isEqual:four], @"Active fourth does not jump to first");
        next = NFBRecentFour(sixApps, sixApps, four, @"f", @[]);
        Check([next isEqual:@[@"a", @"b", @"c", @"f"]], @"Missing current replaces least recent chosen member, no reordering survivors");
        next = NFBRecentFour(sixApps, @[@"f", @"a", @"b", @"c"], next, @"f", @[]);
        Check([next isEqual:@[@"a", @"b", @"c", @"f"]], @"Recency update and repeated refresh keep new active position");
        next = NFBRecentFour(sixApps, sixApps, four, @"a", @[@"a", @"b"]);
        Check([next isEqual:@[@"c", @"d", @"e", @"f"]], @"Favorites excluded before limiting and not reinserted as current");
        Check(NFBRecentFour(@[], sixApps, four, @"a", @[]).count == 0, @"Stale history cannot recreate removed apps");
        next = NFBRecentFour(@[@"a", @"a", @"b"], @[], @[], nil, @[]);
        Check([next isEqual:@[@"a", @"b"]], @"No duplicate icons");
        Check(NFBRevealOffset(0, 233, 347, 316, 62) == 114, @"Scroll down to entire current bottom icon");
        Check(NFBRevealOffset(114, 233, 347, 31, 62) == 0, @"Scroll up to entire current top icon");
        Check(NFBRevealOffset(57, 233, 347, 145, 62) == 57, @"Visible active icon leaves scroll alone");
        Check(NFBRevealOffset(0, 100, 233, 202, 62) == 133, @"Keyboard-shortened viewport reveals current icon");
        Check(NFBContainedRailX(330,390,62,4)==324,@"split rail stays fully on screen during a transient wide window");
        Check(NFBContainedRailX(310,390,62,4)==310,@"split rail retains its normal gap when space is sufficient");
        Check(NFBContainedRailX(-20,390,62,4)==0,@"split rail never starts outside the left screen edge");
        for (NSUInteger row=0;row<7;row++) {
            double side=51.5,step=46.5,viewport=115.25,content=6*step+side;
            double center=NFBRowCenter(7,row,step,side);
            double offset=NFBRevealOffset(123.75,viewport,content,center,side);
            Check(center-side/2>=offset-0.0001 && center+side/2<=offset+viewport+0.0001,
                @"fractional resized rail reveals the entire active row");
        }
        Check(NFBSplitRailTop(200, 600) == 230 && NFBSplitRailTop(100, 1000) == 150, @"Five percent uses split height, not screen height");
        TestEdgeClose *edge = [TestEdgeClose new]; id tap = [NSObject new];
        Check(NFBDispatchRightEdgeTap(edge, tap) && edge.calls == 1 && edge.received == tap, @"Original tap callback invoked exactly once with recognizer");
        Check(!NFBDispatchRightEdgeTap([TestEdgeWrong new], tap), @"ABI mismatch rejected");
        Check(!NFBDispatchRightEdgeTap([NSObject new], tap) && !NFBDispatchRightEdgeTap(edge, nil), @"Missing callback/recognizer rejected");
    
    // Collapsed edge column order: unread apps first (top), recent backgrounds
    // below, so a newly opened app sits at the bottom; duplicates collapse.
    {
        NSMutableOrderedSet *collapsedOrder = [NSMutableOrderedSet orderedSetWithArray:@[@"unreadA", @"unreadB"]];
        [collapsedOrder addObjectsFromArray:@[@"recentC", @"recentD"]];
        Check([collapsedOrder.array isEqual:@[@"unreadA", @"unreadB", @"recentC", @"recentD"]],
              @"collapsed order keeps unread above the recent backgrounds");
        NSMutableOrderedSet *mergedOrder = [NSMutableOrderedSet orderedSetWithArray:@[@"unreadA", @"recentC"]];
        [mergedOrder addObjectsFromArray:@[@"recentC", @"unreadA"]];
        Check([mergedOrder.array isEqual:@[@"unreadA", @"recentC"]],
              @"an app in both groups still appears once in the collapsed order");
    }
    NSLog(@"PASS: queue chronology, per-app isolation, deduplication, consumption, switcher pins, unread clearing and geometry");
    }
    return 0;
}
