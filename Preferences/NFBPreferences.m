#import <UIKit/UIKit.h>
#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <objc/message.h>
#import "../Sources/NFBInterfaces.h"
#import "../Sources/NFBIcon.h"

@interface NFBFavoritesController : UITableViewController
@property(nonatomic, copy) NSArray<NSDictionary *> *apps;
@property(nonatomic, strong) NSMutableArray<NSString *> *selected;
@end

@interface NFBPreferences : PSListController
@end
@implementation NFBPreferences
- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
        NSDictionary *symbols = @{@"Enabled": @"bell.badge.fill",
            @"ShowOnHome": @"house.fill", @"ShowInApps": @"app.fill", @"ClosePreviousSplit": @"rectangle.on.rectangle",
            @"HideInScreenshots": @"eye.slash.fill", @"DebugLogging": @"ladybug.fill", @"HotspotAutoClose": @"personalhotspot", @"HotspotIdleMinutes": @"timer"};
        for (PSSpecifier *specifier in _specifiers) {
            NSString *key = [specifier propertyForKey:@"key"];
            NSString *symbol = key ? symbols[key] : nil;
            if ([[specifier propertyForKey:@"action"] isEqual:@"clearBubbles"]) symbol = @"trash.fill";
            if ([[specifier propertyForKey:@"action"] isEqual:@"chooseFavorites"]) symbol = @"star.fill";
            if (!symbol) continue;
            UIImage *image = [UIImage systemImageNamed:symbol withConfiguration:
                [UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightMedium]];
            image = [image imageWithTintColor:UIColor.systemBlueColor renderingMode:UIImageRenderingModeAlwaysOriginal];
            if (image) [specifier setProperty:image forKey:@"iconImage"];
        }
    }
    return _specifiers;
}
- (id)readPreferenceValue:(PSSpecifier *)specifier {
    CFPreferencesAppSynchronize(CFSTR("local.notifybubbles"));
    id value = CFBridgingRelease(CFPreferencesCopyAppValue(
        (__bridge CFStringRef)[specifier propertyForKey:@"key"], CFSTR("local.notifybubbles")));
    return value ?: [specifier propertyForKey:@"default"];
}
- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    CFPreferencesSetAppValue((__bridge CFStringRef)[specifier propertyForKey:@"key"],
        (__bridge CFPropertyListRef)value, CFSTR("local.notifybubbles"));
    CFPreferencesAppSynchronize(CFSTR("local.notifybubbles"));
    BOOL movieSize=[[specifier propertyForKey:@"key"] isEqual:@"MovieSizePercent"];
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
        movieSize ? CFSTR("local.notifybubbles/movie-size.changed") : CFSTR("local.notifybubbles/preferences.changed"), NULL, NULL, YES);
}
- (void)chooseFavorites {
    [self.navigationController pushViewController:[[NFBFavoritesController alloc] initWithStyle:UITableViewStyleInsetGrouped] animated:YES];
}
- (void)captureArcHierarchy {
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
        CFSTR("local.notifybubbles/arc-diagnostics"), NULL, NULL, YES);
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"ARC 层级采样"
        message:@"请先开启调试日志。点击采样后在 6 秒内返回需要测试的界面，再从右下角呼出 ARC，保持展开至 24 秒采样结束。然后立即导出日志。只读采样，不会调整窗口层级。"
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)clearBubbles {
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
        CFSTR("local.notifybubbles/clear"), NULL, NULL, YES);
}
@end

static id NFBPreferenceObject(id object, NSString *name) { return NFBCheckedObject(object, name); }
@implementation NFBFavoritesController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"自选常用 App";
    CFPreferencesAppSynchronize(CFSTR("local.notifybubbles"));
    id stored = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("FavoriteApps"), CFSTR("local.notifybubbles")));
    self.selected = [NSMutableArray array];
    if ([stored isKindOfClass:NSArray.class]) for (id app in stored)
        if ([app isKindOfClass:NSString.class] && ![self.selected containsObject:app]) [self.selected addObject:app];
    id workspace = NFBPreferenceObject(NSClassFromString(@"LSApplicationWorkspace"), @"defaultWorkspace");
    id installed = NFBPreferenceObject(workspace, @"allInstalledApplications");
    NSMutableDictionary *byID = [NSMutableDictionary dictionary];
    if ([installed isKindOfClass:NSArray.class]) for (id proxy in installed) {
        id app = NFBPreferenceObject(proxy, @"applicationIdentifier");
        id name = NFBPreferenceObject(proxy, @"localizedName");
        if (![app isKindOfClass:NSString.class] || ![app length] || [app isEqual:@"com.apple.springboard"]) continue;
        if (![name isKindOfClass:NSString.class] || ![name length]) continue;
        byID[app] = @{@"id": app, @"name": name};
    }
    // Preserve saved choices even when an app was removed, so it can be deselected.
    for (NSString *app in self.selected) if (!byID[app]) byID[app] = @{@"id": app, @"name": app};
    self.apps = [byID.allValues sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"name"] localizedStandardCompare:b[@"name"]];
    }];
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    (void)tableView; (void)section; return self.apps.count;
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    (void)tableView; (void)section;
    return self.apps.count ? @"点选后即时保存，初始按选择顺序排列，当前 App 不改变排序，只滚动到可见位置。上方常用容器按可用空间显示，其余可滚动查看；从下往上排列，最下面为第一位；已选 App 不再显示在下方容器。" : @"未能读取已安装 App，请重新打开设置并确认插件正常加载。";
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"app"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"app"];
    NSDictionary *app = self.apps[indexPath.row];
    cell.textLabel.text = app[@"name"]; cell.detailTextLabel.text = app[@"id"];
    cell.accessoryType = [self.selected containsObject:app[@"id"]] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    cell.imageView.image = [UIImage systemImageNamed:@"app.fill"];
    cell.imageView.image = NFBApplicationImage(app[@"id"], 0, UIScreen.mainScreen.scale) ?: cell.imageView.image;
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    NSString *app = self.apps[indexPath.row][@"id"];
    if ([self.selected containsObject:app]) [self.selected removeObject:app]; else [self.selected addObject:app];
    CFPreferencesSetAppValue(CFSTR("FavoriteApps"), (__bridge CFPropertyListRef)self.selected, CFSTR("local.notifybubbles"));
    CFPreferencesAppSynchronize(CFSTR("local.notifybubbles"));
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFSTR("local.notifybubbles/preferences.changed"), NULL, NULL, YES);
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    [tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
}
@end
