#import "NFBStatusBand.h"
#import "NFBNativeMovieFit.h"
static BOOL fixtureFitKeyboard;
BOOL NFBKeyboardVisible(void) { return fixtureFitKeyboard; }
@interface FloatingAppWindow : UIView
@property(nonatomic) NSUInteger refreshCount, centerWrites;
@property(nonatomic) BOOL simulateClamp;
@property(nonatomic) double visualScale;
- (CGRect)fixedVirtualSceneFrame;
- (NSInteger)sceneOrientation;
- (NSInteger)containerOrientation;
- (NSInteger)resolvedSceneOrientation;
- (void)refreshScaleLayoutForCurrentVisualScale;
- (void)handlePan:(id)g;
- (void)handleResizeRef:(id)g;
- (void)tojb_scheduler_handleDragPan:(id)g;
- (void)tojb_scheduler_handleResizeButtonPan:(id)g;
@end
@implementation FloatingAppWindow
- (CGRect)fixedVirtualSceneFrame { return CGRectMake(0,0,390,693); }
- (NSInteger)sceneOrientation { return 3; }
- (NSInteger)containerOrientation { return 1; }
- (NSInteger)resolvedSceneOrientation { return 3; }
- (void)setCenter:(CGPoint)c { self.centerWrites++; [super setCenter:c]; }
- (void)refreshScaleLayoutForCurrentVisualScale {
 self.refreshCount++;
 if (self.simulateClamp) self.visualScale=MAX(.35,MIN(.56277,self.visualScale));
 self.transform=CGAffineTransformIdentity;
 self.bounds=CGRectMake(0,0,693*self.visualScale,390*self.visualScale);
}
- (void)handlePan:(id)g { (void)g; }
- (void)handleResizeRef:(id)g { (void)g; }
- (void)tojb_scheduler_handleDragPan:(id)g { (void)g; }
- (void)tojb_scheduler_handleResizeButtonPan:(id)g { (void)g; }
@end
@interface NFBNativeFitTestHost : UIWindow @end
@implementation NFBNativeFitTestHost
- (UIEdgeInsets)safeAreaInsets { return UIEdgeInsetsMake(47,0,34,0); }
@end
static void NFBRunNativeFitTests(void) {
 NFBInstallNativeMovieFit();
 NFBNativeFitTestHost *host=[[NFBNativeFitTestHost alloc] initWithFrame:CGRectMake(0,0,390,844)];
 host.rootViewController=[UIViewController new];host.hidden=NO;
 FloatingAppWindow *video=[[FloatingAppWindow alloc] initWithFrame:CGRectMake(0,0,320,180)];
 video.visualScale=.462;[host.rootViewController.view addSubview:video];
 CGRect lower=CGRectMake(0,300,335,544),area=CGRectMake(0,0,390,844);
 CGFloat safeTop=host.safeAreaInsets.top;
 for (UIWindow *w in host.windowScene.windows) if (!w.hidden) safeTop=MAX(safeTop,w.safeAreaInsets.top);
 UIView *background=[[UIView alloc] initWithFrame:host.bounds];[host addSubview:background];
 CGRect strip=NFBStatusBand(background,lower);
 NFBCheck(CGRectGetMinY(strip)==0 && strip.size.width==host.bounds.size.width && strip.size.height>=47,@"status strip geometry");
 NFBCheck(CGRectIsEmpty(NFBStatusBand(background,CGRectMake(0,10,100,100))),@"status strip must not intersect desktop");
 [background removeFromSuperview];
 CGFloat parentTop=[video.superview convertPoint:CGPointMake(0,safeTop) fromView:host].y;
 for (int i=0;i<100;i++) {
  if (!NFBApplyNativeMovieFit(video,lower,area)) [NSException raise:@"Fit" format:@"native transaction refused"];
  if (fabs(video.center.y-(parentTop+(300-4-parentTop)/2))>.01 || video.frame.size.width>390.01)
   [NSException raise:@"Fit" format:@"centering/size mismatch"];
 }
 double fullScale=video.visualScale;
 CGFloat baselineBottom=CGRectGetMaxY(video.frame);
 NFBConfigureMovieSize(50);NFBApplyNativeMovieFit(video,lower,area);
 if (fabs(video.visualScale-fullScale*.5)>.001) [NSException raise:@"Fit" format:@"slider not absolute half size"];
 NFBConfigureMovieSize(100);NFBApplyNativeMovieFit(video,lower,area);
 if (fabs(video.visualScale-fullScale)>.001) [NSException raise:@"Fit" format:@"slider restore accumulated scale"];
 NFBConfigureMovieSize(150);NFBApplyNativeMovieFit(video,lower,area);
 if (fabs(video.visualScale-fullScale*1.5)>.001) [NSException raise:@"Fit" format:@"150 percent clamped back to safe fit"];
 if (fabs(CGRectGetMaxY(video.frame)-baselineBottom)>.01) [NSException raise:@"Fit" format:@"150 percent bottom drift"];
 for (int i=0;i<20;i++) {
  NFBConfigureMovieSize(110+i%5*10);NFBApplyNativeMovieFit(video,lower,area);
  if (fabs(CGRectGetMaxY(video.frame)-baselineBottom)>.01) [NSException raise:@"Fit" format:@"repeated slider bottom drift"];
 }
 NFBConfigureMovieSize(100);NFBApplyNativeMovieFit(video,lower,area);
 if (fabs(CGRectGetMaxY(video.frame)-baselineBottom)>.01) [NSException raise:@"Fit" format:@"100 percent anchor restore failed"];
 NFBEndNativeMovieFit(video);
 if (fabs(video.visualScale-.462)>.001) [NSException raise:@"Fit" format:@"original scale not restored"];
 NFBApplyNativeMovieFit(video,lower,area);
 NFBHomeSwipeTestPan *pan=[NFBHomeSwipeTestPan new];pan.fixtureState=UIGestureRecognizerStateBegan;
 [video handlePan:pan];video.visualScale=.61;
 NFBApplyNativeMovieFit(video,lower,area);
 if (fabs(video.visualScale-.61)>.001) [NSException raise:@"Fit" format:@"manual scale overwritten"];
 // Explicit slider input must resume this SAME manually-yielded pane.
 NFBConfigureMovieSize(50);NFBApplyNativeMovieFit(video,lower,area);
 NFBCheck(fabs(video.visualScale-.61)<.001,@"slider stole active pan");
 pan.fixtureState=UIGestureRecognizerStateEnded;[video handlePan:pan];
 NFBApplyNativeMovieFit(video,lower,area);
 if (fabs(video.visualScale-fullScale*.5)>.001) [NSException raise:@"Fit" format:@"explicit slider did not resume yielded pane"];
 if (fabs(CGRectGetMaxY(video.frame)-baselineBottom)>.01) [NSException raise:@"Fit" format:@"50 percent bottom drift"];
 for (int i=0;i<20;i++) {
  NFBConfigureMovieSize(50+i%11*10);NFBApplyNativeMovieFit(video,lower,area);
  if (fabs(CGRectGetMaxY(video.frame)-baselineBottom)>.01) [NSException raise:@"Fit" format:@"full range bottom drift"];
 }
 NFBEndNativeMovieFit(video);
 if (fabs(video.visualScale-.61)>.001) [NSException raise:@"Fit" format:@"resume exit overwrote user baseline"];
 // New manual gesture before a lease; stale slider must not beat newer drag.
 NFBConfigureMovieSize(90);pan.fixtureState=UIGestureRecognizerStateBegan;
 [video handlePan:pan];video.visualScale=.49;
 pan.fixtureState=UIGestureRecognizerStateEnded;[video handlePan:pan];
 NFBConfigureMovieSize(90);NFBApplyNativeMovieFit(video,lower,area);
 NFBCheck(!NFBNativeMovieFitCaptured(video) && fabs(video.visualScale-.49)<.001,@"same setting overrides manual without lease");
 NFBConfigureMovieSize(80);NFBApplyNativeMovieFit(video,lower,area);
 NFBCheck(fabs(video.visualScale-fullScale*.8)<.001,@"slider cannot resume without lease");
 NFBConfigureMovieSize(100);pan.fixtureState=UIGestureRecognizerStateChanged;
 [video handlePan:pan];video.visualScale=.53;pan.fixtureState=UIGestureRecognizerStateEnded;
 [video handlePan:pan];NFBApplyNativeMovieFit(video,lower,area);
 NFBCheck(fabs(video.visualScale-.53)<.001,@"older slider won over later pan");
 NFBEndNativeMovieFit(video);NFBConfigureMovieSize(70);NFBApplyNativeMovieFit(video,lower,area);
 NFBCheck(fabs(video.visualScale-fullScale*.7)<.001,@"ended lease blocks newer setting");
 NFBEndNativeMovieFit(video);NFBCheck(fabs(video.visualScale-.53)<.001,@"lost manual baseline");
 video.simulateClamp=YES;NFBConfigureMovieSize(150);
 NFBApplyNativeMovieFit(video,lower,area);
 NSUInteger calls=video.refreshCount,writes=video.centerWrites;
 for(int i=0;i<100;i++) NFBApplyNativeMovieFit(video,lower,area);
 NFBCheck(video.refreshCount==calls && video.centerWrites==writes,@"stable clamp did redundant work");
 video.center=CGPointMake(180,100);writes=video.centerWrites;
 NFBApplyNativeMovieFit(video,lower,area);
 NFBCheck(video.refreshCount==calls && video.centerWrites==writes+1 && fabs(CGRectGetMaxY(video.frame)-baselineBottom)<.01,@"center-only correction");
 video.bounds=CGRectMake(0,0,250,140);NFBApplyNativeMovieFit(video,lower,area);
 NFBCheck(video.refreshCount==calls+1,@"native bounds rewrite ignored");
 CGRect alternateLower=lower;alternateLower.size.height-=.29;
 NFBApplyNativeMovieFit(video,alternateLower,area);
 NFBCheck(video.refreshCount==calls+1,@"irrelevant lower height restarted video");
 CGFloat preKeyboardWidth=video.frame.size.width;
 fixtureFitKeyboard=YES;NFBApplyNativeMovieFit(video,lower,area);
 NFBCheck(video.refreshCount==calls+2,@"keyboard transition ignored");
 NFBCheck(video.frame.size.width<preKeyboardWidth && CGRectGetMinY(video.frame)>=parentTop-.01,@"keyboard did not shrink stale lower");
 CGRect typing=CGRectMake(0,151,390,693);
 NFBApplyNativeMovieFit(video,typing,area);
 NFBCheck(CGRectGetMaxY(video.frame)<=147.01 && CGRectGetMinY(video.frame)>=parentTop-.01,@"keyboard minimum clamp escaped fit");
 calls=video.refreshCount;
 for(int i=0;i<100;i++) NFBApplyNativeMovieFit(video,typing,area);
 NFBCheck(video.refreshCount==calls,@"keyboard clamp repeated refresh");
 fixtureFitKeyboard=NO;NFBApplyNativeMovieFit(video,lower,area);
 NFBCheck(fabs(video.frame.size.width-preKeyboardWidth)<.01 && fabs(CGRectGetMaxY(video.frame)-baselineBottom)<.01,@"keyboard down failed restore");
 NFBCheck(NFBHasManualWindowInput(video),@"manual input marker lost");
 NFBEndNativeMovieFit(video);
 // Replay 79: same upper pane, native scale drift BEFORE WeChat keyboard.
 NFBConfigureMovieSize(108);CGRect normal=CGRectMake(0,248,335,596);
 NFBApplyNativeMovieFit(video,normal,area);double normalScale=video.visualScale;
 for (int i=0;i<10;i++) {
  video.visualScale=.53191;[video refreshScaleLayoutForCurrentVisualScale];
  NFBApplyNativeMovieFit(video,normal,area);
  NFBCheck(fabs(video.visualScale-normalScale)<.001,@"native drift caused permanent yield");
 }
 fixtureFitKeyboard=YES;NFBApplyNativeMovieFit(video,typing,area);
 NFBCheck(CGRectGetMaxY(video.frame)<=147.01 && CGRectGetMinY(video.frame)>=parentTop-.01,@"drift blocked keyboard shrink");
 fixtureFitKeyboard=NO;NFBApplyNativeMovieFit(video,normal,area);
 NFBCheck(fabs(video.visualScale-normalScale)<.001,@"lost slider after keyboard");
 pan.fixtureState=UIGestureRecognizerStateBegan;[video handlePan:pan];
 video.visualScale=.49;[video refreshScaleLayoutForCurrentVisualScale];video.center=CGPointMake(180,138);
 fixtureFitKeyboard=YES;NFBApplyNativeMovieFit(video,typing,area);
 NFBCheck(video.visualScale==.49,@"keyboard stole active gesture");
 pan.fixtureState=UIGestureRecognizerStateEnded;[video handlePan:pan];
 NFBApplyNativeMovieFit(video,typing,area);
 NFBCheck(CGRectGetMaxY(video.frame)<=147.01,@"manual pane did not avoid keyboard");
 fixtureFitKeyboard=NO;NFBApplyNativeMovieFit(video,normal,area);
 NFBCheck(fabs(video.visualScale-.49)<.001 && CGPointEqualToPoint(video.center,CGPointMake(180,138)),@"manual geometry not restored");
 host.hidden=YES;
}
