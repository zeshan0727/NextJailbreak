// Every font on the phone, plus font files you import, each shown as a clock.
#import "NLPrefs.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface NLFontController () <UITableViewDataSource, UITableViewDelegate, UISearchResultsUpdating, UIDocumentPickerDelegate>
@end
@implementation NLFontController {
    UITableView *_list; NLPreview *_preview; NSString *_key, *_prefix;
    NSArray<NSDictionary *> *_apple, *_imported, *_all, *_shown;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Font"; self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    _prefix = [self.specifier propertyForKey:@"nlPrefix"] ?: @"time"; _key = [_prefix stringByAppendingString:@"Font"];
    NLRegisterImportedFonts();
    _apple = @[@{@"name": @"Original", @"title": @"Original"}, @{@"name": @"System", @"title": @"San Francisco"}, @{@"name": @"System Rounded", @"title": @"SF Rounded"},
               @{@"name": @"System Serif / New York", @"title": @"New York"}, @{@"name": @"System Monospaced", @"title": @"SF Mono"}];
    NSMutableArray *all = [NSMutableArray array];
    for (NSString *f in [UIFont.familyNames sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)]) if (![f hasPrefix:@"."] && ![f isEqualToString:@"System Font"]) [all addObject:@{@"name": f, @"title": f}];
    _all = _shown = all; _imported = NLImportedFonts();
    _preview = [NLPreview new]; _preview.focus = [_prefix isEqualToString:@"date"] ? NLElementDate : NLElementTime;
    _list = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleInsetGrouped];
    _list.dataSource = self; _list.delegate = self; _list.rowHeight = 60; _list.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    [self.view addSubview:_list]; [self.view addSubview:_preview];
    UISearchController *s = [[UISearchController alloc] initWithSearchResultsController:nil];
    s.searchResultsUpdater = self; s.obscuresBackgroundDuringPresentation = NO; s.searchBar.placeholder = @"Search fonts";
    self.navigationItem.searchController = s; self.navigationItem.hidesSearchBarWhenScrolling = NO;
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat top = self.view.safeAreaInsets.top, w = self.view.bounds.size.width;
    _preview.frame = CGRectMake(16, top + 8, w - 32, 170);
    _list.frame = CGRectMake(0, top + 186, w, self.view.bounds.size.height - top - 186);
}
- (void)updateSearchResultsForSearchController:(UISearchController *)s {
    NSString *q = [s.searchBar.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    _shown = q.length ? [_all filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"title CONTAINS[cd] %@", q]] : _all;
    [_list reloadData];
}
- (NSArray *)rows:(NSInteger)section { return section == 0 ? _apple : (section == 1 ? _imported : _shown); }
- (NSInteger)numberOfSectionsInTableView:(__unused UITableView *)t { return 3; }
- (NSInteger)tableView:(__unused UITableView *)t numberOfRowsInSection:(NSInteger)s { return (NSInteger)[self rows:s].count + (s == 1); }
- (NSString *)tableView:(__unused UITableView *)t titleForHeaderInSection:(NSInteger)s { return @[@"Apple", @"Imported", @"All Fonts"][s]; }
- (NSString *)tableView:(__unused UITableView *)t titleForFooterInSection:(NSInteger)s { return s == 1 ? @"Add a .ttf or .otf file from Files. Swipe left on an imported font to delete it." : nil; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p {
    UITableViewCell *c = [t dequeueReusableCellWithIdentifier:@"font"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:@"font"];
    c.textLabel.textColor = UIColor.labelColor; c.accessoryType = UITableViewCellAccessoryNone; c.detailTextLabel.text = nil;
    if (p.section == 1 && p.row == (NSInteger)_imported.count) { c.textLabel.text = @"Import Font File"; c.textLabel.textColor = NLTint(); return c; }
    NSDictionary *f = [self rows:p.section][p.row];
    NLText *style = [NLText new]; style.font = f[@"name"]; style.weight = 5;
    c.textLabel.text = f[@"title"];
    c.detailTextLabel.text = [_prefix isEqualToString:@"date"] ? @"Tue 22" : @"12:34";
    c.detailTextLabel.font = NLResolveFont(style, nil, 26, NO); c.detailTextLabel.textColor = UIColor.labelColor;
    if ([f[@"name"] isEqualToString:NLRead(_key)]) c.accessoryType = UITableViewCellAccessoryCheckmark;
    c.tintColor = NLTint();
    return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p {
    [t deselectRowAtIndexPath:p animated:YES];
    if (p.section == 1 && p.row == (NSInteger)_imported.count) {
        UIDocumentPickerViewController *d = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeFont, [UTType typeWithFilenameExtension:@"ttf"], [UTType typeWithFilenameExtension:@"otf"]] asCopy:YES];
        d.delegate = self; [self presentViewController:d animated:YES completion:nil];
        return;
    }
    [self choose:[self rows:p.section][p.row][@"name"]];
}
- (void)choose:(NSString *)name {
    NLSet([_prefix stringByAppendingString:@"FontFace"], nil);
    NLSet(_key, name);
    NLSet([_prefix isEqualToString:@"date"] ? @"customDateEnabled" : @"customTimeEnabled", @YES);
    [_list reloadData];
}
- (BOOL)tableView:(__unused UITableView *)t canEditRowAtIndexPath:(NSIndexPath *)p { return p.section == 1 && p.row < (NSInteger)_imported.count; }
- (void)tableView:(__unused UITableView *)t commitEditingStyle:(__unused UITableViewCellEditingStyle)e forRowAtIndexPath:(NSIndexPath *)p {
    NSDictionary *f = _imported[p.row];
    [NSFileManager.defaultManager removeItemAtPath:f[@"path"] error:nil];
    for (NSString *key in @[@"timeFont", @"dateFont"]) if ([NLRead(key) isEqualToString:f[@"name"]]) NLSet(key, nil);
    _imported = NLImportedFonts(); [_list reloadData];
}
- (void)documentPicker:(__unused UIDocumentPickerViewController *)d didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSString *problem = nil, *name = urls.firstObject ? NLImportFont(urls.firstObject, &problem) : nil;
    if (!name) {
        UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Couldn't import the font" message:problem preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:a animated:YES completion:nil];
        return;
    }
    _imported = NLImportedFonts(); [self choose:name];
}
@end
