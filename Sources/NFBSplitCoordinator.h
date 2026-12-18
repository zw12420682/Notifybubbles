#pragma once
#import <UIKit/UIKit.h>

// Open-specific scene APIs stay behind this contract; the coordinator owns
// state and task cancellation. Only Open integration is in scope.
typedef NS_ENUM(NSUInteger, NFBSplitSnapshotStatus) {
    NFBSplitSnapshotUnknown, NFBSplitSnapshotPresent, NFBSplitSnapshotAbsent
};
@interface NFBSplitSnapshot : NSObject
@property(nonatomic,copy) NSString *sceneIdentity, *lowerApp;
@property(nonatomic,weak) UIView *lowerWindow;
@property(nonatomic) CGRect lowerFrame;
@property(nonatomic) CGSize rootSize;
@property(nonatomic) NSUInteger desktopSessionIdentifier;
@property(nonatomic) NFBSplitSnapshotStatus status;
@end

@protocol NFBSplitBackend <NSObject>
@property(nonatomic, readonly, copy) NSString *identifier;
- (NSString *)sceneIdentity;
- (NFBSplitSnapshot *)captureLayoutInView:(UIView *)root;
- (void)restorePortraitPlacement;
- (BOOL)closeCurrentWindow;
- (BOOL)fullscreenCurrentWindow;
- (BOOL)rotateWindow:(UIView *)window;
- (void)closeDesktop;
- (BOOL)replaceWindowWithDesktop:(UIView *)window;
- (BOOL)desktopActive;
- (NSUInteger)desktopSessionIdentifier;
@end

typedef NS_ENUM(NSUInteger, NFBSplitPhase) {
    NFBSplitPhaseDisabled, NFBSplitPhaseLocked, NFBSplitPhaseNormal
};

@interface NFBSplitCoordinator : NSObject
+ (instancetype)shared;
@property(nonatomic, readonly) NSUInteger generation;
// Changes for explicit user operations, not keyboard/layout observation sync.
@property(nonatomic, readonly) NSUInteger operationEpoch;
@property(nonatomic, readonly) NFBSplitPhase phase;
@property(nonatomic,strong,readonly) NFBSplitSnapshot *snapshot;
// Called on main queue, before reading layout. No timers are created here.
- (void)updateEnabled:(BOOL)enabled locked:(BOOL)locked keyboard:(BOOL)keyboard;
- (void)reconcile;
- (void)schedulePortraitRestoreAfter:(NSTimeInterval)delay;
- (NFBSplitSnapshot *)captureLayoutInView:(UIView *)root;
- (BOOL)keyboardRailFitsSnapshot:(NFBSplitSnapshot *)snapshot;
- (BOOL)replaceWindowWithDesktop:(UIView *)window;
- (void)closeDesktop;
- (void)beginUserWindowOperation;
- (BOOL)closeCurrentWindow;
- (BOOL)fullscreenCurrentWindow;
- (BOOL)rotateWindow:(UIView *)window;
// Engine replacement is explicit and rejected while a session is active.
- (BOOL)installBackend:(id<NFBSplitBackend>)backend;
@end
