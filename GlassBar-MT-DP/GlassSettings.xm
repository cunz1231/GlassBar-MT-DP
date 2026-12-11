// GlassBar 应用内设置面板（长按标签栏呼出）
// 与原版 FishGlass 的 FGSettingController 功能对应：
// 开关、样式、圆角、内缩、隐藏文字、隐藏/排序 Tab。

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "GlassSettings.h"

@interface GBSettingController ()
@property (nonatomic, weak) UITabBar *bar;
@property (nonatomic, strong) NSMutableArray<NSString *> *titles;
@property (nonatomic, strong) NSMutableArray<NSNumber *> *hiddenFlags; // NO = 隐藏
@end

@implementation GBSettingController

- (instancetype)initWithTabBar:(UITabBar *)bar {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) {
        _bar = bar;

        NSArray<NSString *> *all = GBTabTitles(bar);
        _titles = [all mutableCopy] ?: [NSMutableArray array];

        NSSet<NSString *> *hidden = [NSSet setWithArray:
                                     [[NSUserDefaults standardUserDefaults] arrayForKey:kPrefHiddenTabs] ?: @[]];
        _hiddenFlags = [NSMutableArray array];
        for (NSString *t in _titles) {
            [_hiddenFlags addObject:@(![hidden containsObject:t])];
        }
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];

    self.title = @"GlassBar";

    UINavigationBarAppearance *app = [[UINavigationBarAppearance alloc] init];
    [app configureWithOpaqueBackground];
    self.navigationController.navigationBar.standardAppearance = app;
    self.navigationController.navigationBar.scrollEdgeAppearance = app;

    self.navigationItem.leftBarButtonItem =
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                      target:self action:@selector(gb_done)];
    self.navigationItem.rightBarButtonItem = self.editButtonItem;

    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 56;
}

#pragma mark - 持久化

- (void)gb_save {
    NSMutableArray<NSString *> *hidden = [NSMutableArray array];
    for (NSUInteger i = 0; i < _titles.count; i++) {
        if (i < _hiddenFlags.count && !_hiddenFlags[i].boolValue) {
            [hidden addObject:_titles[i]];
        }
    }
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    [d setObject:hidden forKey:kPrefHiddenTabs];
    [d setObject:_titles forKey:kPrefOrder];
    [d synchronize];
}

- (void)gb_done {
    [self gb_save];
    GBPostChanged();
    [self dismissViewControllerAnimated:YES completion:nil];
}

#pragma mark - 单元格构造

- (UITableViewCell *)gb_switchCellWithTitle:(NSString *)title
                                          on:(BOOL)on
                                      action:(SEL)action {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault
                                                   reuseIdentifier:nil];
    cell.textLabel.text = title;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    UISwitch *sw = [[UISwitch alloc] init];
    sw.on = on;
    [sw addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    cell.accessoryView = sw;
    return cell;
}

- (UITableViewCell *)gb_segCellWithIndex:(NSInteger)index action:(SEL)action {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault
                                                   reuseIdentifier:nil];
    cell.textLabel.text = @"样式";
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    UISegmentedControl *seg = [[UISegmentedControl alloc] initWithItems:
                               @[ @"超薄", @"薄", @"标准", @"镀铬", @"渐变" ]];
    seg.selectedSegmentIndex = index;
    [seg addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    cell.accessoryView = seg;
    return cell;
}

- (UITableViewCell *)gb_sliderCellWithTitle:(NSString *)title
                                      value:(CGFloat)value
                                        max:(CGFloat)max
                                     action:(SEL)action {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1
                                                   reuseIdentifier:nil];
    cell.textLabel.text = title;
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%.0f", value];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;

    UISlider *slider = [[UISlider alloc] init];
    slider.minimumValue = 0;
    slider.maximumValue = max;
    slider.value = value;
    slider.tag = 0;
    [slider addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    // 让 detailTextLabel 随滑动实时更新
    objc_setAssociatedObject(slider, "gbDetailLabel", cell.detailTextLabel, OBJC_ASSOCIATION_ASSIGN);
    cell.accessoryView = slider;
    return cell;
}

- (UITableViewCell *)gb_tabCellWithTitle:(NSString *)title on:(BOOL)on index:(NSInteger)index {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault
                                                   reuseIdentifier:nil];
    cell.textLabel.text = title;
    cell.textLabel.numberOfLines = 1;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    UISwitch *sw = [[UISwitch alloc] init];
    sw.on = on;
    sw.tag = index;
    [sw addTarget:self action:@selector(gb_toggleTab:) forControlEvents:UIControlEventValueChanged];
    cell.accessoryView = sw;
    return cell;
}

#pragma mark - 动作

- (void)gb_toggleGlass:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:kPrefEnabled];
    [[NSUserDefaults standardUserDefaults] synchronize];
    GBPostChanged();
}

- (void)gb_style:(UISegmentedControl *)sender {
    [[NSUserDefaults standardUserDefaults] setInteger:sender.selectedSegmentIndex forKey:kPrefStyle];
    [[NSUserDefaults standardUserDefaults] synchronize];
    GBPostChanged();
}

- (void)gb_radius:(UISlider *)sender {
    [[NSUserDefaults standardUserDefaults] setDouble:sender.value forKey:kPrefRadius];
    [[NSUserDefaults standardUserDefaults] synchronize];
    UILabel *detail = objc_getAssociatedObject(sender, "gbDetailLabel");
    detail.text = [NSString stringWithFormat:@"%.0f", sender.value];
    GBPostChanged();
}

- (void)gb_inset:(UISlider *)sender {
    [[NSUserDefaults standardUserDefaults] setDouble:sender.value forKey:kPrefInset];
    [[NSUserDefaults standardUserDefaults] synchronize];
    UILabel *detail = objc_getAssociatedObject(sender, "gbDetailLabel");
    detail.text = [NSString stringWithFormat:@"%.0f", sender.value];
    GBPostChanged();
}

- (void)gb_toggleTitle:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:kPrefHideTitle];
    [[NSUserDefaults standardUserDefaults] synchronize];
    GBPostChanged();
}

- (void)gb_toggleDim:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:kPrefDimBg];
    [[NSUserDefaults standardUserDefaults] synchronize];
    GBPostChanged();
}

- (void)gb_toggleTab:(UISwitch *)sender {
    NSInteger idx = sender.tag;
    if (idx >= 0 && idx < _hiddenFlags.count) {
        _hiddenFlags[idx] = @(sender.on);
    }
    [self gb_save];
    GBPostChanged();
}

#pragma mark - TableView

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 3;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return 4;               // 启用 / 样式 / 圆角 / 内缩
    if (section == 1) return 2;               // 隐藏文字 / 压暗背景
    return _titles.count;                     // 每个 Tab 一行
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return @"玻璃效果";
    if (section == 1) return @"标签栏";
    return @"Tab 管理";
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 2) {
        return _titles.count ? @"开关控制显示/隐藏；点右上角\"编辑\"可拖动排序。改动即时生效。"
                             : @"未识别到 Tab（可在 Tweak.xm 的 kGBExtraItemHints 中补充类名关键词）。";
    }
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];

    if (indexPath.section == 0) {
        switch (indexPath.row) {
            case 0:
                return [self gb_switchCellWithTitle:@"启用玻璃效果"
                                                 on:[d boolForKey:kPrefEnabled]
                                             action:@selector(gb_toggleGlass:)];
            case 1: {
                NSInteger idx = [d objectForKey:kPrefStyle] ? [d integerForKey:kPrefStyle] : 1;
                return [self gb_segCellWithIndex:idx action:@selector(gb_style:)];
            }
            case 2: {
                CGFloat v = [d objectForKey:kPrefRadius] ? [d doubleForKey:kPrefRadius] : 18;
                return [self gb_sliderCellWithTitle:@"圆角" value:v max:28 action:@selector(gb_radius:)];
            }
            case 3: {
                CGFloat v = [d objectForKey:kPrefInset] ? [d doubleForKey:kPrefInset] : 0;
                return [self gb_sliderCellWithTitle:@"左右内缩" value:v max:32 action:@selector(gb_inset:)];
            }
        }
    }

    if (indexPath.section == 1) {
        if (indexPath.row == 0) {
            return [self gb_switchCellWithTitle:@"隐藏 Tab 文字"
                                             on:[d boolForKey:kPrefHideTitle]
                                         action:@selector(gb_toggleTitle:)];
        }
        if ([d objectForKey:kPrefDimBg] == nil) [d setBool:YES forKey:kPrefDimBg];
        return [self gb_switchCellWithTitle:@"压暗自带背景（让玻璃透出）"
                                         on:[d boolForKey:kPrefDimBg]
                                     action:@selector(gb_toggleDim:)];
    }

    BOOL on = (indexPath.row < _hiddenFlags.count) ? _hiddenFlags[indexPath.row].boolValue : YES;
    return [self gb_tabCellWithTitle:_titles[indexPath.row] on:on index:indexPath.row];
}

#pragma mark - 编辑（排序）

- (UITableViewCellEditingStyle)tableView:(UITableView *)tableView
           editingStyleForRowAtIndexPath:(NSIndexPath *)indexPath {
    return UITableViewCellEditingStyleNone;
}

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
    return indexPath.section == 2;
}

- (BOOL)tableView:(UITableView *)tableView canMoveRowAtIndexPath:(NSIndexPath *)indexPath {
    return indexPath.section == 2;
}

- (NSIndexPath *)tableView:(UITableView *)tableView
targetIndexPathForMoveFromRowAtIndexPath:(NSIndexPath *)sourceIndexPath
       toProposedIndexPath:(NSIndexPath *)proposedDestinationIndexPath {
    if (proposedDestinationIndexPath.section != 2) {
        return [NSIndexPath indexPathForRow:_titles.count - 1 inSection:2];
    }
    return proposedDestinationIndexPath;
}

- (void)tableView:(UITableView *)tableView
moveRowAtIndexPath:(NSIndexPath *)fromIndexPath
      toIndexPath:(NSIndexPath *)toIndexPath {
    NSString *t = _titles[fromIndexPath.row];
    [_titles removeObjectAtIndex:fromIndexPath.row];
    [_titles insertObject:t atIndex:toIndexPath.row];

    NSNumber *f = _hiddenFlags[fromIndexPath.row];
    [_hiddenFlags removeObjectAtIndex:fromIndexPath.row];
    [_hiddenFlags insertObject:f atIndex:toIndexPath.row];

    [self gb_save];
    GBPostChanged();
}

- (void)setEditing:(BOOL)editing animated:(BOOL)animated {
    [super setEditing:editing animated:animated];
    [self.tableView setEditing:editing animated:animated];
}

@end
