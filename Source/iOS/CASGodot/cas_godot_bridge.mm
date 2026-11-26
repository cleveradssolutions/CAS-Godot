#import <AVFoundation/AVFoundation.h>
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
@import CleverAdsSolutions;

#include "cas_godot_bridge.h"

// MARK: Helpers

static std::string to_std_string(NSString *value) {
	return value != nil ? std::string(value.UTF8String ?: "") : std::string();
}

static NSString *to_ns_string(const std::string &value) {
	return [NSString stringWithUTF8String:value.c_str()] ?: @"";
}

static NSArray<NSString *> *to_ns_array(const std::vector<std::string> &values) {
	NSMutableArray<NSString *> *result = [NSMutableArray array];
	for (const std::string &value : values) {
		[result addObject:to_ns_string(value)];
	}
	return result;
}

static void run_on_main(dispatch_block_t block) {
	if (NSThread.isMainThread) {
		block();
	} else {
		dispatch_async(dispatch_get_main_queue(), block);
	}
}

static bool read_bool(const CASGodotValue &value, BOOL *r_value) {
	if (value.type == CASGodotValue::BOOL) {
		*r_value = value.bool_value;
	} else if (value.type == CASGodotValue::INT) {
		*r_value = value.int_value != 0;
	} else {
		return false;
	}
	return true;
}

static bool read_int(const CASGodotValue &value, NSInteger *r_value) {
	if (value.type != CASGodotValue::INT) {
		return false;
	}
	*r_value = (NSInteger)value.int_value;
	return true;
}

/// NIL gives nil.
static bool read_string(const CASGodotValue &value, NSString **r_value) {
	if (value.type == CASGodotValue::STRING) {
		*r_value = to_ns_string(value.string_value);
	} else if (value.type == CASGodotValue::NIL) {
		*r_value = nil;
	} else {
		return false;
	}
	return true;
}

static CASGodotAdInfo make_info(CASContentInfo *info) {
	CASGodotAdInfo result;
	result.format = to_std_string(info.format.label);
	result.source_name = to_std_string(info.sourceName);
	result.source_id = (int)info.sourceID;
	result.source_unit_id = to_std_string(info.sourceUnitID);
	result.creative_id = to_std_string(info.creativeID);
	result.revenue = info.revenue;
	result.revenue_precision = (int)info.revenuePrecision;
	result.placement = to_std_string(info.placement);
	result.impression_depth = (int64_t)info.impressionDepth;
	result.revenue_total = info.revenueTotal;
	return result;
}

static void send_event(CASGodotAdFormat format, CASGodotAdEvent event, CASError *error, CASContentInfo *info) {
	// Copy now: SDK objects may change before the block runs.
	bool has_error = error != nil;
	CASGodotAdError error_data;
	if (has_error) {
		error_data.code = (int)error.code;
		error_data.message = to_std_string(error.description);
	}
	bool has_info = info != nil;
	CASGodotAdInfo info_data = has_info ? make_info(info) : CASGodotAdInfo();
	run_on_main(^{
		cas_godot_on_ad_event(format, event, has_error ? &error_data : nullptr, has_info ? &info_data : nullptr);
	});
}

// MARK: State

static NSString *cas_id = nil;
/// One manager per session, created by the first `initialize`.
static CASMediationManager *manager = nil;
static BOOL is_initialized = NO;
static bool has_init_result = false;
static CASGodotInitResult init_result;

// Game pause while a fullscreen ad is on screen.
static BOOL pause_game_during_ads = YES;
static BOOL game_paused_by_ad = NO;

static void pause_game_for_ad() {
	if (pause_game_during_ads && !game_paused_by_ad) {
		game_paused_by_ad = YES;
		cas_godot_set_game_paused(true);
	}
}

static void resume_game_after_ad() {
	if (game_paused_by_ad) {
		game_paused_by_ad = NO;
		cas_godot_set_game_paused(false);
	}
}
static CASConsentFlow *presented_consent_flow = nil;

/// Ad of one format with its options. Options are kept before the SDK object exists and after destroy.
@protocol CASGodotAd <NSObject>
- (void)load;
- (BOOL)isLoaded;
- (void)show;
- (void)destroy;
/// NO for an option the format does not support or a wrong value type.
- (BOOL)setOption:(NSString *)name value:(const CASGodotValue &)value;
@end

// MARK: Interstitial, rewarded, app open

/// Upper bound of the buffer size per format.
static const NSInteger MAX_BUFFER_SIZE = 4;

/// All ads of one fullscreen format. Buffer size 0: one slot without autoload, loaded by `load`.
/// Buffer size 1-4: that many slots with autoload. Slots are long-lived SDK objects: a shown ad
/// stays in its slot and loads new content by itself with autoload. `show` presents the loaded
/// slot with the highest revenue.
@interface CASGodotScreenAd : NSObject <CASGodotAd, CASScreenContentDelegate, CASImpressionDelegate>
@property (nonatomic, readonly) CASGodotAdFormat format;
/// CASInterstitial, CASRewarded or CASAppOpen.
@property (nonatomic, strong) NSMutableArray<id<CASScreenContent>> *slots;
/// 0: one slot loaded by `load` only.
@property (nonatomic) NSInteger bufferSize;
// nil: not set, the default is used.
@property (nonatomic, strong) NSNumber *autoshowEnabled;
@property (nonatomic, strong) NSNumber *minInterval;
@property (nonatomic, copy) NSString *placement;
@property (nonatomic, copy) NSString *serverSideVerificationData;
- (instancetype)initWithFormat:(CASGodotAdFormat)format;
/// Creates or destroys slots to match the buffer size and applies the options to every slot.
/// NO before `initialize` (no CAS ID).
- (BOOL)updateSlots;
- (NSInteger)loadedCount;
- (CASContentInfo *)readyContentInfo;
@end

@implementation CASGodotScreenAd

- (instancetype)initWithFormat:(CASGodotAdFormat)format {
	self = [super init];
	if (self) {
		_format = format;
		_slots = [NSMutableArray array];
	}
	return self;
}

- (id<CASScreenContent>)createAd {
	id<CASScreenContent> ad;
	switch (self.format) {
		case CASGodotAdFormat::INTERSTITIAL:
			ad = [[CASInterstitial alloc] initWithCasID:cas_id];
			break;
		case CASGodotAdFormat::REWARDED:
			ad = [[CASRewarded alloc] initWithCasID:cas_id];
			break;
		default:
			ad = [[CASAppOpen alloc] initWithCasID:cas_id];
			break;
	}
	ad.delegate = self;
	ad.impressionDelegate = self;
	return ad;
}

- (BOOL)updateSlots {
	if (cas_id == nil) {
		return NO;
	}
	NSInteger target = MAX(self.bufferSize, (NSInteger)1);
	while ((NSInteger)self.slots.count > target) {
		[self.slots.lastObject destroy];
		[self.slots removeLastObject];
	}
	while ((NSInteger)self.slots.count < target) {
		[self.slots addObject:[self createAd]];
	}
	BOOL autoload = self.bufferSize > 0;
	for (id ad in self.slots) {
		[self applyOptionsTo:ad autoload:autoload];
	}
	return YES;
}

- (void)applyOptionsTo:(id)ad autoload:(BOOL)autoload {
	((id<CASScreenContent>)ad).isAutoloadEnabled = autoload;
	((id<CASScreenContent>)ad).placement = self.placement;
	if ([ad isKindOfClass:CASInterstitial.class]) {
		CASInterstitial *interstitial = ad;
		if (self.autoshowEnabled != nil) {
			interstitial.isAutoshowEnabled = self.autoshowEnabled.boolValue;
		}
		if (self.minInterval != nil) {
			interstitial.minInterval = self.minInterval.integerValue;
		}
	} else if ([ad isKindOfClass:CASAppOpen.class]) {
		if (self.autoshowEnabled != nil) {
			((CASAppOpen *)ad).isAutoshowEnabled = self.autoshowEnabled.boolValue;
		}
	} else if ([ad isKindOfClass:CASRewarded.class]) {
		((CASRewarded *)ad).serverSideVerificationData = self.serverSideVerificationData;
	}
}

- (BOOL)setOption:(NSString *)name value:(const CASGodotValue &)value {
	BOOL flag;
	NSInteger number;
	NSString *text;
	CASGodotAdFormat format = self.format;
	if ([name isEqualToString:@"placement"] && read_string(value, &text)) {
		self.placement = text;
	} else if ([name isEqualToString:@"autoshow_enabled"] && read_bool(value, &flag) &&
			format != CASGodotAdFormat::REWARDED) {
		self.autoshowEnabled = @(flag);
	} else if ([name isEqualToString:@"min_interval"] && read_int(value, &number) &&
			format == CASGodotAdFormat::INTERSTITIAL) {
		self.minInterval = @(number);
	} else if ([name isEqualToString:@"server_side_verification_data"] && read_string(value, &text) &&
			format == CASGodotAdFormat::REWARDED) {
		self.serverSideVerificationData = text;
	} else {
		return NO;
	}
	if (self.slots.count > 0) {
		[self updateSlots];
	}
	return YES;
}

- (void)load {
	if (![self updateSlots]) {
		send_event(self.format, CASGodotAdEvent::FAILED_TO_LOAD, CASError.notInitialized, nil);
		return;
	}
	for (id<CASScreenContent> ad in self.slots) {
		if (!ad.isAdLoaded) {
			[ad loadAd];
		}
	}
}

/// Before `initialize` the size is kept and applied by `initialize`.
- (void)setBufferSize:(NSInteger)size {
	_bufferSize = MIN(MAX(size, (NSInteger)0), MAX_BUFFER_SIZE);
	// Slots with autoload load by themselves.
	if (_bufferSize > 0 || self.slots.count > 0) {
		[self updateSlots];
	}
}

- (NSInteger)loadedCount {
	NSInteger count = 0;
	for (id<CASScreenContent> ad in self.slots) {
		if (ad.isAdLoaded) {
			count++;
		}
	}
	return count;
}

- (BOOL)isLoaded {
	return [self readyAd] != nil;
}

/// Loaded slot with the highest revenue. Slots without content info lose to priced ones,
/// with equal revenue the earlier slot wins.
- (id<CASScreenContent>)readyAd {
	id<CASScreenContent> best = nil;
	double best_revenue = -1.0;
	for (id<CASScreenContent> ad in self.slots) {
		if (!ad.isAdLoaded) {
			continue;
		}
		CASContentInfo *info = ad.contentInfo;
		double revenue = info != nil ? info.revenue : -1.0;
		if (best == nil || revenue > best_revenue) {
			best = ad;
			best_revenue = revenue;
		}
	}
	return best;
}

- (CASContentInfo *)readyContentInfo {
	return [self readyAd].contentInfo;
}

- (void)show {
	id ad = [self readyAd];
	if (ad == nil) {
		send_event(self.format, CASGodotAdEvent::FAILED_TO_SHOW,
				cas_id == nil ? CASError.notInitialized : CASError.notReady, nil);
		return;
	}
	// nil: the SDK presents from the top view controller of the key window.
	if ([ad isKindOfClass:CASRewarded.class]) {
		CASGodotAdFormat format = self.format;
		[(CASRewarded *)ad presentFromViewController:nil
							userDidEarnRewardHandler:^(CASContentInfo *info) {
								send_event(format, CASGodotAdEvent::EARNED_REWARD, nil, info);
							}];
	} else if ([ad isKindOfClass:CASInterstitial.class]) {
		[(CASInterstitial *)ad presentFromViewController:nil];
	} else {
		[(CASAppOpen *)ad presentFromViewController:nil];
	}
}

- (void)destroy {
	for (id<CASScreenContent> ad in self.slots) {
		[ad destroy];
	}
	[self.slots removeAllObjects];
}

- (void)screenAdDidLoadContent:(id<CASScreenContent>)ad {
	send_event(self.format, CASGodotAdEvent::LOADED, nil, nil);
}

- (void)screenAd:(id<CASScreenContent>)ad didFailToLoadWithError:(CASError *)error {
	send_event(self.format, CASGodotAdEvent::FAILED_TO_LOAD, error, nil);
}

- (void)screenAdWillPresentContent:(id<CASScreenContent>)ad {
	send_event(self.format, CASGodotAdEvent::SHOWED, nil, nil);
	pause_game_for_ad();
	// Godot resumes the game when the app becomes active again (return from Safari or the App Store)
	// and when an audio interruption ends: pause it again while the ad is on screen.
	[NSNotificationCenter.defaultCenter addObserver:self
										   selector:@selector(gameDidResume:)
											   name:UIApplicationDidBecomeActiveNotification
											 object:nil];
	[NSNotificationCenter.defaultCenter addObserver:self
										   selector:@selector(gameDidResume:)
											   name:AVAudioSessionInterruptionNotification
											 object:nil];
}

- (void)gameDidResume:(NSNotification *)notification {
	// After Godot handled the notification.
	dispatch_async(dispatch_get_main_queue(), ^{
		if (game_paused_by_ad) {
			cas_godot_set_game_paused(true);
		}
	});
}

- (void)adDidClose {
	[NSNotificationCenter.defaultCenter removeObserver:self name:UIApplicationDidBecomeActiveNotification object:nil];
	[NSNotificationCenter.defaultCenter removeObserver:self name:AVAudioSessionInterruptionNotification object:nil];
	resume_game_after_ad();
}

- (void)screenAd:(id<CASScreenContent>)ad didFailToPresentWithError:(CASError *)error {
	[self adDidClose];
	send_event(self.format, CASGodotAdEvent::FAILED_TO_SHOW, error, nil);
}

- (void)screenAdDidClickContent:(id<CASScreenContent>)ad {
	send_event(self.format, CASGodotAdEvent::CLICKED, nil, nil);
}

- (void)screenAdDidDismissContent:(id<CASScreenContent>)ad {
	// Resume first: the game handles `dismissed` while running.
	[self adDidClose];
	send_event(self.format, CASGodotAdEvent::DISMISSED, nil, nil);
}

- (void)adDidRecordImpressionWithInfo:(CASContentInfo *)info {
	send_event(self.format, CASGodotAdEvent::IMPRESSION, nil, info);
}

@end

// MARK: Banner, MREC

// Values of CASBanner.Size and CASBanner.Position in GDScript.
enum class CASGodotBannerSize : int {
	BANNER = 1,
	ADAPTIVE = 2,
	LEADERBOARD = 4,
	MREC = 5,
};

enum class CASGodotBannerPosition : int {
	TOP_CENTER = 0,
	TOP_LEFT,
	TOP_RIGHT,
	BOTTOM_CENTER,
	BOTTOM_LEFT,
	BOTTOM_RIGHT,
	MIDDLE_CENTER,
	MIDDLE_LEFT,
	MIDDLE_RIGHT,
};

/// The view controller of the Godot view. Banners are added to its view, over the game.
static UIViewController *godot_view_controller() {
	// Godot 4.5+: `GDTAppDelegateService.viewController` (drivers/apple_embedded/app_delegate_service.h).
	Class service = NSClassFromString(@"GDTAppDelegateService");
	SEL selector = NSSelectorFromString(@"viewController");
	if (service != Nil && [service respondsToSelector:selector]) {
		UIViewController *(*getter)(id, SEL) = (UIViewController * (*)(id, SEL))[service methodForSelector:selector];
		UIViewController *controller = getter(service, selector);
		if (controller != nil) {
			return controller;
		}
	}
	for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
		if (![scene isKindOfClass:UIWindowScene.class]) {
			continue;
		}
		for (UIWindow *window in ((UIWindowScene *)scene).windows) {
			if (window.isKeyWindow && window.rootViewController != nil) {
				return window.rootViewController;
			}
		}
	}
	return nil;
}

/// Invisible view that fills the safe area of the Godot view. UIKit lays it out again whenever the
/// safe area size changes (rotation, window resize): the moment to recalculate an adaptive banner.
/// UIDeviceOrientationDidChangeNotification is not used: it is posted only after
/// `beginGeneratingDeviceOrientationNotifications`, which neither Godot nor the CAS SDK calls.
@interface CASGodotSafeAreaObserver : UIView
@property (nonatomic, copy) void (^onResize)(void);
@end

@implementation CASGodotSafeAreaObserver {
	CGSize _size;
}

- (void)layoutSubviews {
	[super layoutSubviews];
	if (CGSizeEqualToSize(_size, self.bounds.size)) {
		return;
	}
	_size = self.bounds.size;
	if (self.onResize != nil) {
		// After the layout pass.
		dispatch_async(dispatch_get_main_queue(), self.onResize);
	}
}

@end

@interface CASGodotBanner : NSObject <CASGodotAd, CASBannerDelegate, CASImpressionDelegate>
@property (nonatomic, readonly) CASGodotAdFormat format;
@property (nonatomic, strong) CASBannerView *view;
@property (nonatomic, strong) CASGodotSafeAreaObserver *safeAreaObserver;
@property (nonatomic) CASGodotBannerSize sizeType;
@property (nonatomic) CASGodotBannerPosition position;
@property (nonatomic) CGFloat offsetX;
@property (nonatomic) CGFloat offsetY;
@property (nonatomic) BOOL visible;
/// The view shows an ad: set on the first load. `CASBannerView.isAdLoaded` alone is not used for
/// the rect, it can be NO while a refreshed ad is loading over the visible one.
@property (nonatomic) BOOL hasContent;
@property (nonatomic) BOOL autoloadEnabled;
@property (nonatomic, copy) NSString *placement;
/// -1: the global `CAS.settings.bannerRefreshInterval`, 0: refresh disabled.
@property (nonatomic) NSInteger refreshInterval;
@property (nonatomic, strong) NSArray<NSLayoutConstraint *> *positionConstraints;
- (instancetype)initWithFormat:(CASGodotAdFormat)format;
- (void)hide;
- (BOOL)getRect:(int *)r_rect;
@end

@implementation CASGodotBanner

- (instancetype)initWithFormat:(CASGodotAdFormat)format {
	self = [super init];
	if (self) {
		_format = format;
		_sizeType = format == CASGodotAdFormat::MREC ? CASGodotBannerSize::MREC : CASGodotBannerSize::ADAPTIVE;
		_position = CASGodotBannerPosition::BOTTOM_CENTER;
		_refreshInterval = -1;
	}
	return self;
}

- (CASSize *)adSizeInView:(UIView *)container {
	switch (self.sizeType) {
		case CASGodotBannerSize::BANNER:
			return CASSize.banner;
		case CASGodotBannerSize::LEADERBOARD:
			return CASSize.leaderboard;
		case CASGodotBannerSize::MREC:
			return CASSize.mediumRectangle;
		case CASGodotBannerSize::ADAPTIVE:
			break;
	}
	CGFloat width = container.safeAreaLayoutGuide.layoutFrame.size.width;
	if (width <= 0) {
		width = container.bounds.size.width;
	}
	return [CASSize getAdaptiveBannerForMaxWidth:MIN(width, CASSize.leaderboard.width)];
}

- (CASBannerView *)getOrCreateView {
	if (self.view != nil || cas_id == nil) {
		return self.view;
	}
	UIViewController *controller = godot_view_controller();
	if (controller == nil) {
		return nil;
	}
	UIView *container = controller.view;
	CASBannerView *view = [[CASBannerView alloc] initWithCasID:cas_id
														  size:[self adSizeInView:container]
														origin:CGPointZero];
	view.isAutoloadEnabled = self.autoloadEnabled;
	view.placement = self.placement;
	view.hidden = !self.visible;
	view.delegate = self;
	view.impressionDelegate = self;
	view.rootViewController = controller;
	view.translatesAutoresizingMaskIntoConstraints = NO;
	[container addSubview:view];

	// The whole ad stays inside the safe area, offsets cannot move it out.
	UILayoutGuide *safe_area = container.safeAreaLayoutGuide;
	[NSLayoutConstraint activateConstraints:@[
		[view.topAnchor constraintGreaterThanOrEqualToAnchor:safe_area.topAnchor],
		[view.bottomAnchor constraintLessThanOrEqualToAnchor:safe_area.bottomAnchor],
		[view.leftAnchor constraintGreaterThanOrEqualToAnchor:safe_area.leftAnchor],
		[view.rightAnchor constraintLessThanOrEqualToAnchor:safe_area.rightAnchor],
	]];
	self.view = view;
	[self updatePosition];
	if (self.refreshInterval >= 0) {
		[self updateRefreshInterval];
	}

	CASGodotSafeAreaObserver *observer = [[CASGodotSafeAreaObserver alloc] initWithFrame:CGRectZero];
	observer.userInteractionEnabled = NO;
	observer.translatesAutoresizingMaskIntoConstraints = NO;
	__weak CASGodotBanner *weak_self = self;
	observer.onResize = ^{
		[weak_self updateSize];
	};
	[container insertSubview:observer atIndex:0];
	[NSLayoutConstraint activateConstraints:@[
		[observer.topAnchor constraintEqualToAnchor:safe_area.topAnchor],
		[observer.bottomAnchor constraintEqualToAnchor:safe_area.bottomAnchor],
		[observer.leftAnchor constraintEqualToAnchor:safe_area.leftAnchor],
		[observer.rightAnchor constraintEqualToAnchor:safe_area.rightAnchor],
	]];
	self.safeAreaObserver = observer;
	return view;
}

- (void)updateSize {
	CASBannerView *view = self.view;
	if (view.superview == nil) {
		return;
	}
	CASSize *size = [self adSizeInView:view.superview];
	if (size.width == view.adSize.width && size.height == view.adSize.height) {
		return;
	}
	BOOL reload = view.isAdLoaded && !view.isAutoloadEnabled;
	view.adSize = size;
	if (reload) {
		// CASBannerView.adSize: with autoload disabled, load again after a size change.
		[view loadAd];
	}
}

- (void)updatePosition {
	CASBannerView *view = self.view;
	if (view.superview == nil) {
		return;
	}
	if (self.positionConstraints != nil) {
		[NSLayoutConstraint deactivateConstraints:self.positionConstraints];
	}
	UILayoutGuide *safe_area = view.superview.safeAreaLayoutGuide;
	NSLayoutConstraint *vertical;
	switch (self.position) {
		case CASGodotBannerPosition::TOP_CENTER:
		case CASGodotBannerPosition::TOP_LEFT:
		case CASGodotBannerPosition::TOP_RIGHT:
			vertical = [view.topAnchor constraintEqualToAnchor:safe_area.topAnchor constant:self.offsetY];
			break;
		case CASGodotBannerPosition::BOTTOM_CENTER:
		case CASGodotBannerPosition::BOTTOM_LEFT:
		case CASGodotBannerPosition::BOTTOM_RIGHT:
			vertical = [view.bottomAnchor constraintEqualToAnchor:safe_area.bottomAnchor constant:-self.offsetY];
			break;
		default:
			vertical = [view.centerYAnchor constraintEqualToAnchor:safe_area.centerYAnchor constant:self.offsetY];
			break;
	}
	NSLayoutConstraint *horizontal;
	switch (self.position) {
		case CASGodotBannerPosition::TOP_LEFT:
		case CASGodotBannerPosition::BOTTOM_LEFT:
		case CASGodotBannerPosition::MIDDLE_LEFT:
			horizontal = [view.leftAnchor constraintEqualToAnchor:safe_area.leftAnchor constant:self.offsetX];
			break;
		case CASGodotBannerPosition::TOP_RIGHT:
		case CASGodotBannerPosition::BOTTOM_RIGHT:
		case CASGodotBannerPosition::MIDDLE_RIGHT:
			horizontal = [view.rightAnchor constraintEqualToAnchor:safe_area.rightAnchor constant:-self.offsetX];
			break;
		default:
			horizontal = [view.centerXAnchor constraintEqualToAnchor:safe_area.centerXAnchor constant:self.offsetX];
			break;
	}
	// Lower than the safe area constraints: a large offset stops at the safe area edge.
	vertical.priority = UILayoutPriorityDefaultHigh;
	horizontal.priority = UILayoutPriorityDefaultHigh;
	self.positionConstraints = @[ vertical, horizontal ];
	[NSLayoutConstraint activateConstraints:self.positionConstraints];
}

- (void)updateRefreshInterval {
	if (self.view == nil) {
		return;
	}
	if (self.refreshInterval < 0) {
		// Not set: the global interval, the SDK default.
		self.view.refreshInterval = CAS.settings.bannerRefreshInterval;
	} else if (self.refreshInterval == 0) {
		[self.view disableAdRefresh];
	} else {
		self.view.refreshInterval = self.refreshInterval;
	}
}

- (BOOL)setOption:(NSString *)name value:(const CASGodotValue &)value {
	BOOL flag;
	NSInteger number;
	NSString *text;
	if ([name isEqualToString:@"autoload_enabled"] && read_bool(value, &flag)) {
		self.autoloadEnabled = flag;
		self.view.isAutoloadEnabled = flag;
	} else if ([name isEqualToString:@"placement"] && read_string(value, &text)) {
		self.placement = text;
		self.view.placement = text;
	} else if ([name isEqualToString:@"size"] && read_int(value, &number) && self.format == CASGodotAdFormat::BANNER) {
		if (number != (int)CASGodotBannerSize::BANNER && number != (int)CASGodotBannerSize::ADAPTIVE &&
				number != (int)CASGodotBannerSize::LEADERBOARD) {
			return NO;
		}
		self.sizeType = (CASGodotBannerSize)number;
		[self updateSize];
	} else if ([name isEqualToString:@"position"] && read_int(value, &number)) {
		if (number < (int)CASGodotBannerPosition::TOP_CENTER || number > (int)CASGodotBannerPosition::MIDDLE_RIGHT) {
			return NO;
		}
		self.position = (CASGodotBannerPosition)number;
		[self updatePosition];
	} else if ([name isEqualToString:@"offset_x"] && read_int(value, &number)) {
		self.offsetX = number;
		[self updatePosition];
	} else if ([name isEqualToString:@"offset_y"] && read_int(value, &number)) {
		self.offsetY = number;
		[self updatePosition];
	} else if ([name isEqualToString:@"refresh_interval"] && read_int(value, &number) && number >= -1) {
		self.refreshInterval = number;
		[self updateRefreshInterval];
	} else {
		return NO;
	}
	return YES;
}

- (void)load {
	CASBannerView *view = [self getOrCreateView];
	if (view == nil) {
		send_event(self.format, CASGodotAdEvent::FAILED_TO_LOAD, CASError.notInitialized, nil);
		return;
	}
	[view loadAd];
}

- (BOOL)isLoaded {
	return self.hasContent || self.view.isAdLoaded;
}

- (void)show {
	self.visible = YES;
	// Created here too: with autoload enabled `show()` is enough.
	[self getOrCreateView].hidden = NO;
}

- (void)hide {
	self.visible = NO;
	self.view.hidden = YES;
}

- (void)destroy {
	[self.safeAreaObserver removeFromSuperview];
	self.safeAreaObserver = nil;
	[self.view destroy];
	[self.view removeFromSuperview];
	self.view = nil;
	self.positionConstraints = nil;
	self.hasContent = NO;
}

- (BOOL)getRect:(int *)r_rect {
	CASBannerView *view = self.view;
	UIView *container = view.superview;
	if (container == nil || !self.visible || ![self isLoaded]) {
		return NO;
	}
	// Constraints are applied on the next layout pass.
	[container layoutIfNeeded];
	// Godot window pixels = Godot view points * contentScaleFactor (godot_view_apple_embedded.mm).
	CGFloat scale = container.contentScaleFactor;
	CGRect frame = view.frame;
	r_rect[0] = (int)lround(frame.origin.x * scale);
	r_rect[1] = (int)lround(frame.origin.y * scale);
	r_rect[2] = (int)lround(frame.size.width * scale);
	r_rect[3] = (int)lround(frame.size.height * scale);
	return YES;
}

- (void)bannerAdViewDidLoad:(CASBannerView *)view {
	self.hasContent = YES;
	send_event(self.format, CASGodotAdEvent::LOADED, nil, nil);
}

- (void)bannerAdView:(CASBannerView *)adView didFailWith:(CASError *)error {
	send_event(self.format, CASGodotAdEvent::FAILED_TO_LOAD, error, nil);
}

- (void)bannerAdViewDidRecordClick:(CASBannerView *)adView {
	send_event(self.format, CASGodotAdEvent::CLICKED, nil, nil);
}

- (void)adDidRecordImpressionWithInfo:(CASContentInfo *)info {
	send_event(self.format, CASGodotAdEvent::IMPRESSION, nil, info);
}

@end

static NSMutableDictionary<NSNumber *, id<CASGodotAd>> *ads = nil;

static id<CASGodotAd> get_ad(CASGodotAdFormat format) {
	if (ads == nil) {
		ads = [NSMutableDictionary dictionary];
	}
	NSNumber *key = @((int)format);
	if (ads[key] == nil) {
		if (cas_godot_is_view_format((int)format)) {
			ads[key] = [[CASGodotBanner alloc] initWithFormat:format];
		} else {
			ads[key] = [[CASGodotScreenAd alloc] initWithFormat:format];
		}
	}
	return ads[key];
}

static CASGodotBanner *get_banner(CASGodotAdFormat format) {
	return cas_godot_is_view_format((int)format) ? (CASGodotBanner *)get_ad(format) : nil;
}

static CASGodotScreenAd *get_screen_ad(CASGodotAdFormat format) {
	return cas_godot_is_view_format((int)format) ? nil : (CASGodotScreenAd *)get_ad(format);
}

// MARK: Plugin -> CAS

void cas_bridge_initialize(const std::string &p_cas_id, const CASGodotInitOptions &options) {
	NSString *identifier = to_ns_string(p_cas_id);
	if (cas_id != nil) {
		// One CAS ID per session.
		if (![cas_id isEqualToString:identifier]) {
			CASGodotInitResult result;
			result.error = "Only one CAS ID is supported per session";
			cas_godot_on_initialized(result);
			return;
		}
		// One manager per session: in progress, its completion emits `initialized`.
		if (!has_init_result) {
			return;
		}
		// Already initialized: report the result again. After a failure: build a new manager.
		if (init_result.error.empty()) {
			cas_godot_on_initialized(init_result);
			return;
		}
	}
	cas_id = identifier;
	has_init_result = false;

	if (options.target_audience >= 0) {
		CAS.settings.taggedAudience = (CASAudience)options.target_audience;
	}
	if (!options.test_device_ids.empty()) {
		[CAS.settings setTestDeviceWithIds:to_ns_array(options.test_device_ids)];
	}

	CASManagerBuilder *builder = [CAS buildManager];
	[builder withTestAdMode:options.test_mode];
	CASConsentFlow *consent_flow = [[CASConsentFlow alloc] initWithEnabled:options.show_consent_form_if_required];
	if (options.debug_geography >= 0) {
		consent_flow.debugGeography = (CASUserDebugGeography)options.debug_geography;
	}
	[builder withConsentFlow:consent_flow];
	for (const auto &extra : options.mediation_extras) {
		[builder withMediationExtras:to_ns_string(extra.second) forKey:to_ns_string(extra.first)];
	}
	[builder withFramework:@"Godot" version:to_ns_string(options.framework_version)];
	[builder withCompletionHandler:^(CASInitialConfig *config) {
		CASGodotInitResult result;
		result.error = to_std_string(config.error);
		result.country_code = to_std_string(config.countryCode);
		result.is_consent_required = config.isConsentRequired;
		result.consent_flow_status = (int)config.consentFlowStatus;
		run_on_main(^{
			is_initialized = result.error.empty();
			has_init_result = true;
			init_result = result;
			cas_godot_on_initialized(result);
		});
	}];
	manager = [builder createWithCasId:identifier];

	// Buffers set before `initialize`.
	for (id<CASGodotAd> ad in ads.allValues) {
		if ([(id)ad isKindOfClass:CASGodotScreenAd.class] && ((CASGodotScreenAd *)ad).bufferSize > 0) {
			[(CASGodotScreenAd *)ad updateSlots];
		}
	}
}

bool cas_bridge_is_initialized() {
	return is_initialized;
}

std::string cas_bridge_get_sdk_version() {
	return to_std_string([CAS getSDKVersion]);
}

void cas_bridge_show_consent_flow() {
	CASConsentFlow *flow = [[CASConsentFlow alloc] init];
	flow.completionHandler = ^(CASConsentFlowStatus status) {
		run_on_main(^{
			presented_consent_flow = nil;
			cas_godot_on_consent_flow_dismissed((int)status);
		});
	};
	// Kept alive until the completion handler is called.
	presented_consent_flow = flow;
	[flow present];
}

bool cas_bridge_set_setting(const std::string &p_name, const CASGodotValue &value) {
	NSString *name = to_ns_string(p_name);
	BOOL flag;
	NSInteger number;
	NSString *text;
	if ([name isEqualToString:@"debug_logging_enabled"] && read_bool(value, &flag)) {
		CAS.settings.debugMode = flag;
	} else if ([name isEqualToString:@"ad_sounds_muted"] && read_bool(value, &flag)) {
		CAS.settings.mutedAdSounds = flag;
	} else if ([name isEqualToString:@"trial_ad_free_interval"] && read_int(value, &number)) {
		CAS.settings.trialAdFreeInterval = (uint64_t)MAX(number, (NSInteger)0);
	} else if ([name isEqualToString:@"user_id"] && read_string(value, &text)) {
		CAS.targetingOptions.userID = text;
	} else if ([name isEqualToString:@"user_age"] && read_int(value, &number)) {
		CAS.targetingOptions.age = number;
	} else if ([name isEqualToString:@"user_gender"] && read_int(value, &number)) {
		CAS.targetingOptions.gender = (CASGender)number;
	} else if ([name isEqualToString:@"app_keywords"] && value.type == CASGodotValue::STRING_LIST) {
		CAS.targetingOptions.keywords = to_ns_array(value.list_value);
	} else if ([name isEqualToString:@"app_keywords"] && value.type == CASGodotValue::NIL) {
		CAS.targetingOptions.keywords = nil;
	} else if ([name isEqualToString:@"app_content_url"] && read_string(value, &text)) {
		CAS.targetingOptions.contentUrl = text;
	} else if ([name isEqualToString:@"location_collection_enabled"] && read_bool(value, &flag)) {
		CAS.targetingOptions.locationCollectionEnabled = flag;
	} else if ([name isEqualToString:@"pause_game_during_ads"] && read_bool(value, &flag)) {
		pause_game_during_ads = flag;
	} else {
		return false;
	}
	return true;
}

void cas_bridge_load_ad(CASGodotAdFormat format) {
	[get_ad(format) load];
}

bool cas_bridge_is_ad_loaded(CASGodotAdFormat format) {
	return [get_ad(format) isLoaded];
}

void cas_bridge_show_ad(CASGodotAdFormat format) {
	[get_ad(format) show];
}

void cas_bridge_set_ad_buffer_size(CASGodotAdFormat format, int size) {
	get_screen_ad(format).bufferSize = size;
}

int cas_bridge_get_loaded_ad_count(CASGodotAdFormat format) {
	if (cas_godot_is_view_format((int)format)) {
		return [get_ad(format) isLoaded] ? 1 : 0;
	}
	return (int)[get_screen_ad(format) loadedCount];
}

bool cas_bridge_get_ad_content_info(CASGodotAdFormat format, CASGodotAdInfo *r_info) {
	CASContentInfo *info = cas_godot_is_view_format((int)format) ? get_banner(format).view.contentInfo
																  : [get_screen_ad(format) readyContentInfo];
	if (info == nil) {
		return false;
	}
	*r_info = make_info(info);
	return true;
}

void cas_bridge_hide_ad(CASGodotAdFormat format) {
	[get_banner(format) hide];
}

bool cas_bridge_get_ad_rect(CASGodotAdFormat format, int r_rect[4]) {
	return [get_banner(format) getRect:r_rect];
}

void cas_bridge_destroy_ad(CASGodotAdFormat format) {
	[get_ad(format) destroy];
}

bool cas_bridge_set_ad_option(CASGodotAdFormat format, const std::string &name, const CASGodotValue &value) {
	return [get_ad(format) setOption:to_ns_string(name) value:value];
}

void cas_bridge_restart_interstitial_interval() {
	[CAS.settings restartInterstitialInterval];
}

void cas_bridge_shutdown() {
	for (id<CASGodotAd> ad in ads.allValues) {
		[ad destroy];
	}
	[ads removeAllObjects];
	game_paused_by_ad = NO;
	presented_consent_flow = nil;
	manager = nil;
	cas_id = nil;
	is_initialized = NO;
	has_init_result = false;
}