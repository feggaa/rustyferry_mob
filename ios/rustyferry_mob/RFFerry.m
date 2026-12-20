#import "RFBonjour.h"
#import "rustyferry_mob-Swift.h"
#import <React/RCTBridgeModule.h>
#import <React/RCTInvalidating.h>
#import <React/RCTUtils.h>
#import <AVFoundation/AVFoundation.h>
#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <errno.h>
#import <string.h>
#import <unistd.h>

// Rust's static archive uses Apple security and networking APIs.
@import Security;
@import SystemConfiguration;

extern char *ferry_request(const char *input);
extern void ferry_free(char *output);

static NSString *RFJSON(NSDictionary *object, NSError **error)
{
  NSData *json = [NSJSONSerialization dataWithJSONObject:object options:0 error:error];
  return json ? [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding] : nil;
}

static NSURL *RFFolder(NSSearchPathDirectory directory, NSError **error)
{
  NSFileManager *files = NSFileManager.defaultManager;
  NSURL *base = [files URLForDirectory:directory inDomain:NSUserDomainMask
                   appropriateForURL:nil create:YES error:error];
  if (!base) return nil;
  NSURL *folder = [base URLByAppendingPathComponent:@"Ferry" isDirectory:YES];
  if (![files createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:error]) {
    return nil;
  }
  return folder;
}

static NSString *const RFFolderBookmark = @"FerryFolderBookmark";
static NSString *const RFPreferences = @"FerryPreferences";

static BOOL RFIsBoolean(id value)
{
  return [value isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID();
}

static NSError *RFFolderError(NSString *message)
{
  return [NSError errorWithDomain:@"RustyFerry.Folder" code:1 userInfo:@{NSLocalizedDescriptionKey: message}];
}

static BOOL RFCheckDestination(NSURL *folder, NSURL *inbox, NSError **error)
{
  NSFileManager *files = NSFileManager.defaultManager;
  NSURLRelationship relationship;
  if (!folder.isFileURL || ![[files attributesOfItemAtPath:inbox.path error:error].fileType isEqual:NSFileTypeDirectory] ||
      ![[files attributesOfItemAtPath:folder.path error:error].fileType isEqual:NSFileTypeDirectory]) {
    if (!*error) *error = RFFolderError(@"Expected an accessible folder.");
    return NO;
  }
  if (![files getRelationship:&relationship ofDirectoryAtURL:inbox.URLByResolvingSymlinksInPath
                    toItemAtURL:folder.URLByResolvingSymlinksInPath error:error]) return NO;
  if (relationship != NSURLRelationshipOther) {
    *error = RFFolderError(@"Choose a folder outside the Ferry inbox.");
    return NO;
  }
  return YES;
}

static NSString *RFSaveKey(NSDictionary *attributes)
{
  return [NSString stringWithFormat:@"FerrySaved-%@-%.6f-%@", attributes[NSFileSystemFileNumber],
          [attributes[NSFileModificationDate] timeIntervalSince1970], attributes[NSFileSize]];
}

static BOOL RFCheckReceivedItem(NSURL *item, NSMutableArray<NSString *> *keys, NSError **error)
{
  NSFileManager *files = NSFileManager.defaultManager;
  NSDictionary *attributes = [files attributesOfItemAtPath:item.path error:error];
  NSString *type = attributes.fileType;
  if (!type) return NO;
  if ([type isEqual:NSFileTypeRegular]) {
    [keys addObject:RFSaveKey(attributes)];
    return YES;
  }
  if (![type isEqual:NSFileTypeDirectory]) {
    *error = RFFolderError(@"Received items must be regular files or folders without links.");
    return NO;
  }
  NSArray<NSURL *> *children = [files contentsOfDirectoryAtURL:item includingPropertiesForKeys:nil options:0 error:error];
  if (!children) return NO;
  for (NSURL *child in children) {
    if (!RFCheckReceivedItem(child, keys, error)) return NO;
  }
  return YES;
}

static NSError *RFCopyItem(NSURL *source, NSURL *folder)
{
  NSString *name = source.lastPathComponent;
  NSString *extension = source.hasDirectoryPath ? @"" : name.pathExtension;
  NSString *stem = extension.length ? name.stringByDeletingPathExtension : name;
  for (NSUInteger number = 1; ; number++) {
    NSString *candidate = name;
    if (number > 1) {
      candidate = [NSString stringWithFormat:@"%@ (%lu)", stem, (unsigned long)number];
      if (extension.length) candidate = [candidate stringByAppendingPathExtension:extension];
    }
    NSURL *target = [folder URLByAppendingPathComponent:candidate];
    NSError *error = nil;
    // Let the copy claim the name rather than racing a separate existence check.
    if ([NSFileManager.defaultManager copyItemAtURL:source toURL:target error:&error]) return nil;
    if (![error.domain isEqual:NSCocoaErrorDomain] || error.code != NSFileWriteFileExistsError || number >= 10000) {
      return error ?: RFFolderError(@"Could not copy a received item.");
    }
  }
}

static NSError *RFCopyReceived(NSArray *paths, NSURL *folder, NSURL *inbox)
{
  if (![paths isKindOfClass:NSArray.class]) return RFFolderError(@"Expected an array of received paths.");
  for (NSString *path in paths) {
    if (![path isKindOfClass:NSString.class] || !path.isAbsolutePath ||
        ![path.stringByDeletingLastPathComponent isEqual:inbox.path] ||
        [path.lastPathComponent isEqual:@"."] || [path.lastPathComponent isEqual:@".."] ||
        [path rangeOfString:@"\0"].location != NSNotFound) {
      return RFFolderError(@"Expected a top-level Ferry inbox path.");
    }
  }
  for (NSString *path in paths) {
    NSURL *source = [inbox URLByAppendingPathComponent:path.lastPathComponent];
    NSFileCoordinator *coordinator = [[NSFileCoordinator alloc] initWithFilePresenter:nil];
    NSError *coordinationError = nil;
    __block NSError *copyError = nil;
    NSMutableArray<NSString *> *keys = [NSMutableArray array];
    [coordinator coordinateReadingItemAtURL:source options:NSFileCoordinatorReadingWithoutChanges
                          writingItemAtURL:folder options:0 error:&coordinationError
                                byAccessor:^(NSURL *item, NSURL *destination) {
      if (![item.URLByResolvingSymlinksInPath.URLByDeletingLastPathComponent.path
            isEqual:inbox.URLByResolvingSymlinksInPath.path]) {
        copyError = RFFolderError(@"The received item moved outside the inbox.");
        return;
      }
      if (!RFCheckDestination(destination, inbox, &copyError) || !RFCheckReceivedItem(item, keys, &copyError)) return;
      copyError = RFCopyItem(item, destination);
    }];
    if (coordinationError || copyError) return coordinationError ?: copyError;
    for (NSString *key in keys) [NSUserDefaults.standardUserDefaults setBool:YES forKey:key];
  }
  return nil;
}

@interface RFFerry : NSObject <RCTBridgeModule, RCTInvalidating, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate, UIDocumentInteractionControllerDelegate>
@end

@implementation RFFerry {
  dispatch_queue_t _worker;
  RFTransferMonitor *_transfers;
  dispatch_queue_t _folderQueue;
  NSString *_deviceName;
  RFBonjour *_bonjour;
  NSUInteger _discoveryGeneration;
  BOOL _everyone;
  NSMutableDictionary<NSString *, NSURL *> *_staged;
  NSMutableDictionary<NSString *, NSURL *> *_previews;

  // Picker state belongs to UIKit's main queue, not the Rust worker.
  UIDocumentPickerViewController *_picker;
  UIDocumentInteractionController *_viewer;
  BOOL _choosingFolder;
  NSString *_exportKey;
  RCTPromiseResolveBlock _resolvePick;
  RCTPromiseRejectBlock _rejectPick;
}

RCT_EXPORT_MODULE(Ferry)

+ (BOOL)requiresMainQueueSetup
{
  return YES;
}

- (instancetype)init
{
  if ((self = [super init])) {
    _deviceName = UIDevice.currentDevice.name;
    _worker = dispatch_queue_create("rustyferry.requests", DISPATCH_QUEUE_SERIAL);
    __weak RFFerry *weakSelf = self;
    dispatch_queue_t worker = _worker;
    _transfers = [[RFTransferMonitor alloc] initWithRefresh:^{
      dispatch_async(worker, ^{ [weakSelf refreshProgress]; });
    }];
    _folderQueue = dispatch_queue_create("rustyferry.folders", DISPATCH_QUEUE_SERIAL);
    _staged = [NSMutableDictionary dictionary];
    _previews = [NSMutableDictionary dictionary];
  }
  return self;
}

- (NSString *)startRequest:(NSDictionary *)request error:(NSError **)error
{
  NSURL *state = RFFolder(NSApplicationSupportDirectory, error);
  if (!state) return nil;
  NSURL *inbox = RFFolder(NSDocumentDirectory, error);
  if (!inbox) return nil;

  NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
  NSString *suffix = [defaults stringForKey:@"FerryNameSuffix"];
  if (!suffix.length) {
    suffix = [NSUUID.UUID.UUIDString substringToIndex:8];
    [defaults setObject:suffix forKey:@"FerryNameSuffix"];
  }
  NSMutableDictionary *start = [request mutableCopy];
  start[@"state"] = state.path;
  start[@"inbox"] = inbox.path;
  start[@"name"] = [NSString stringWithFormat:@"%@-%@", _deviceName, suffix];
  return RFJSON(start, error);
}

- (void)clearPaths:(NSArray *)paths
{
  if (![paths isKindOfClass:NSArray.class]) return;
  for (id path in paths) {
    if (![path isKindOfClass:NSString.class]) continue;
    // Never use a caller-supplied path for deletion or recursively delete a directory.
    NSURL *file = _staged[path];
    if (!file) continue;
    if (unlink(file.fileSystemRepresentation) == 0 || errno == ENOENT) {
      NSURL *preview = _previews[path];
      if (preview) unlink(preview.fileSystemRepresentation);
      [_previews removeObjectForKey:path];
      [_staged removeObjectForKey:path];
      rmdir(file.URLByDeletingLastPathComponent.fileSystemRepresentation);
    }
  }
}

- (NSDictionary *)describeFile:(NSURL *)file error:(NSError **)error
{
  NSDictionary<NSFileAttributeKey, id> *attributes =
      [NSFileManager.defaultManager attributesOfItemAtPath:file.path error:error];
  if (!attributes) return nil;
  NSString *extension = file.pathExtension.lowercaseString;
  UTType *type = [UTType typeWithFilenameExtension:extension];
  NSString *mime = type.preferredMIMEType ?: @"application/octet-stream";
  NSString *mediaType = [type conformsToType:UTTypeImage] ? @"image" :
                        [type conformsToType:UTTypeMovie] ? @"video" : @"file";
  NSString *previewPath = [self createPreviewForFile:file mediaType:mediaType];
  NSMutableDictionary *details = [@{
    @"path": file.path,
    @"name": file.lastPathComponent,
    @"size": attributes[NSFileSize] ?: @0,
    @"mime": mime,
    @"mediaType": mediaType
  } mutableCopy];
  if (previewPath) {
    details[@"previewPath"] = previewPath;
    _previews[file.path] = [NSURL fileURLWithPath:previewPath];
  }
  return details;
}

- (NSString *)createPreviewForFile:(NSURL *)file mediaType:(NSString *)mediaType
{
  UIImage *image = nil;
  if ([mediaType isEqualToString:@"image"]) {
    image = [UIImage imageWithContentsOfFile:file.path];
  } else if ([mediaType isEqualToString:@"video"]) {
    AVAssetImageGenerator *generator =
        [AVAssetImageGenerator assetImageGeneratorWithAsset:[AVURLAsset URLAssetWithURL:file options:nil]];
    generator.appliesPreferredTrackTransform = YES;
    CGImageRef frame = [generator copyCGImageAtTime:CMTimeMakeWithSeconds(0.1, 600)
                                         actualTime:NULL error:nil];
    if (frame) {
      image = [UIImage imageWithCGImage:frame];
      CGImageRelease(frame);
    }
  }
  if (!image) return nil;

  NSURL *cache = [NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES];
  NSURL *folder = [cache URLByAppendingPathComponent:@"RustyFerryPreviews" isDirectory:YES];
  if (![NSFileManager.defaultManager createDirectoryAtURL:folder
                             withIntermediateDirectories:YES attributes:nil error:nil]) return nil;
  NSURL *thumbnail = [folder URLByAppendingPathComponent:
      [NSString stringWithFormat:@"%@.jpg", NSUUID.UUID.UUIDString]];
  NSData *jpeg = UIImageJPEGRepresentation(image, 0.82);
  return jpeg && [jpeg writeToURL:thumbnail options:NSDataWritingAtomic error:nil] ? thumbnail.path : nil;
}

- (NSDictionary *)stageFile:(NSURL *)source keepSource:(BOOL)keepSource error:(NSError **)error
{
  NSFileManager *files = NSFileManager.defaultManager;
  NSString *name = source.lastPathComponent;
  if (!source.isFileURL || !name.length || [name isEqualToString:@"."] || [name isEqualToString:@".."] ||
      ![[files attributesOfItemAtPath:source.path error:error].fileType isEqualToString:NSFileTypeRegular]) {
    return nil;
  }
  NSURL *cache = RFFolder(NSCachesDirectory, error);
  if (!cache) return nil;
  NSURL *folder = [cache URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
  if (![files createDirectoryAtURL:folder withIntermediateDirectories:NO attributes:nil error:error]) {
    return nil;
  }
  NSURL *file = [folder URLByAppendingPathComponent:name isDirectory:NO];
  // Keep the shared batch intact until every file is staged. Picker imports are disposable copies.
  BOOL staged = keepSource ? [files copyItemAtURL:source toURL:file error:error]
                           : [files moveItemAtURL:source toURL:file error:error];
  if (!staged) {
    rmdir(folder.fileSystemRepresentation);
    return nil;
  }
  _staged[file.path] = file;
  NSDictionary *details = [self describeFile:file error:error];
  if (!details) {
    [self clearPaths:@[file.path]];
    return nil;
  }
  return details;
}

- (NSString *)takeSharedFiles:(NSError **)error
{
  NSFileManager *files = NSFileManager.defaultManager;
  NSString *group = [NSBundle.mainBundle objectForInfoDictionaryKey:@"FerryAppGroup"];
  NSURL *root = [files containerURLForSecurityApplicationGroupIdentifier:group];
  if (!root) return @"{\"files\":[]}";
  NSArray<NSURL *> *entries = [files contentsOfDirectoryAtURL:root includingPropertiesForKeys:nil options:0 error:error];
  if (!entries) return nil;
  for (NSURL *batch in entries) {
    if (![batch.lastPathComponent hasPrefix:@"Ready-"] ||
        ![[files attributesOfItemAtPath:batch.path error:NULL].fileType isEqual:NSFileTypeDirectory]) continue;
    NSArray *items = [files contentsOfDirectoryAtPath:batch.path error:error];
    if (!items) return nil;
    NSMutableArray *selection = [NSMutableArray array];
    for (NSUInteger index = 0; index < items.count; index++) {
      NSURL *folder = [batch URLByAppendingPathComponent:@(index).stringValue isDirectory:YES];
      NSArray *urls = [files contentsOfDirectoryAtURL:folder includingPropertiesForKeys:nil options:0 error:error];
      NSURL *source = urls.firstObject;
      NSDictionary *details = nil;
      if (urls.count == 1 && [source.URLByResolvingSymlinksInPath.URLByDeletingLastPathComponent.path
          isEqual:folder.URLByResolvingSymlinksInPath.path] &&
          [[files attributesOfItemAtPath:folder.path error:error].fileType isEqual:NSFileTypeDirectory]) {
        details = [self stageFile:source keepSource:YES error:error];
      }
      if (!details) {
        [self clearPaths:[selection valueForKey:@"path"]];
        return nil;
      }
      [selection addObject:details];
    }
    NSString *result = RFJSON(@{@"files": selection}, error);
    if (!result || ![files removeItemAtURL:batch error:error]) {
      [self clearPaths:[selection valueForKey:@"path"]];
      return nil;
    }
    return result;
  }
  return @"{\"files\":[]}";
}

- (NSDictionary *)inspectFile:(NSString *)path inbox:(NSURL *)inbox error:(NSError **)error
{
  NSString *prefix = [inbox.path stringByAppendingString:@"/"];
  if (![path hasPrefix:prefix]) return nil;
  NSURL *file = [NSURL fileURLWithPath:path].URLByStandardizingPath;
  if (![file.path hasPrefix:prefix]) return nil;
  return [self describeFile:file error:error];
}

- (NSString *)inspectPaths:(NSArray *)paths error:(NSError **)error
{
  NSURL *inbox = RFFolder(NSDocumentDirectory, error);
  if (!inbox) return nil;
  NSMutableArray<NSDictionary *> *files = [NSMutableArray array];
  for (id path in paths) {
    if (![path isKindOfClass:NSString.class]) continue;
    NSDictionary *details = [self inspectFile:path inbox:inbox error:error];
    if (details) [files addObject:details];
  }
  return RFJSON(@{@"files": files}, error);
}

- (NSString *)folderResult:(NSDictionary *)request selection:(NSURL *)selection error:(NSError **)error
{
  NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
  if ([@"resetFolder" isEqual:request[@"op"]]) {
    [defaults removeObjectForKey:RFFolderBookmark];
    return RFJSON(@{@"folder": @""}, error);
  }
  BOOL copying = [@"copyReceived" isEqual:request[@"op"]];
  NSURL *folder = selection;
  BOOL stale = NO;
  if (!folder) {
    NSData *bookmark = [defaults dataForKey:RFFolderBookmark];
    if (!bookmark) return copying ? @"{}" : RFJSON(@{@"folder": @""}, error);
    folder = [NSURL URLByResolvingBookmarkData:bookmark options:NSURLBookmarkResolutionWithoutUI
                                 relativeToURL:nil bookmarkDataIsStale:&stale error:error];
    if (!folder) return nil;
  }
  if (![folder startAccessingSecurityScopedResource]) {
    *error = RFFolderError(@"Folder permission unavailable. Choose the folder again.");
    return nil;
  }
  @try {
    NSURL *inbox = RFFolder(NSDocumentDirectory, error);
    if (!inbox || !RFCheckDestination(folder, inbox, error)) return nil;
    if (selection || stale) {
      // On iOS a minimal bookmark from the open-in-place picker retains the grant.
      NSData *bookmark = [folder bookmarkDataWithOptions:NSURLBookmarkCreationMinimalBookmark
                         includingResourceValuesForKeys:nil relativeToURL:nil error:error];
      if (!bookmark) return nil;
      [defaults setObject:bookmark forKey:RFFolderBookmark];
    }
    if (copying) {
      *error = RFCopyReceived(request[@"paths"], folder, inbox);
      return *error ? nil : @"{}";
    }
    NSString *name = [NSFileManager.defaultManager displayNameAtPath:folder.path];
    return RFJSON(@{@"folder": name ?: folder.lastPathComponent}, error);
  } @finally {
    [folder stopAccessingSecurityScopedResource];
  }
}

- (void)requestFolder:(NSDictionary *)request selection:(NSURL *)selection
              resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject
{
  dispatch_async(_folderQueue, ^{
    NSError *error = nil;
    NSString *result = [self folderResult:request selection:selection error:&error];
    if (result) resolve(result);
    else reject(@"E_FOLDER", error.localizedDescription ?: @"Could not access the selected folder.", error);
  });
}

- (UIViewController *)documentInteractionControllerViewControllerForPreview:(UIDocumentInteractionController *)controller
{
  return RCTPresentedViewController();
}

- (void)documentInteractionControllerDidEndPreview:(UIDocumentInteractionController *)controller
{
  if (_viewer == controller) _viewer = nil;
}

- (void)documentInteractionControllerDidDismissOpenInMenu:(UIDocumentInteractionController *)controller
{
  if (_viewer == controller) _viewer = nil;
}

- (void)handleFile:(NSString *)path operation:(NSString *)op resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject
{
  if (![path isKindOfClass:NSString.class] || !path.isAbsolutePath) {
    reject(@"E_OPEN", @"Invalid file path.", nil);
    return;
  }
  NSError *error = nil;
  NSURL *file = [op isEqual:@"open"] ? _staged[path] : nil;
  NSFileManager *files = NSFileManager.defaultManager;
  if (!file) {
    NSURL *inbox = RFFolder(NSDocumentDirectory, &error);
    file = [NSURL fileURLWithPath:path].URLByResolvingSymlinksInPath;
    NSString *prefix = [inbox.URLByResolvingSymlinksInPath.path stringByAppendingString:@"/"];
    if (!prefix || ![file.path hasPrefix:prefix]) file = nil;
  }
  NSDictionary *attributes = file ? [files attributesOfItemAtPath:file.path error:&error] : nil;
  if (![attributes.fileType isEqual:NSFileTypeRegular]) {
    reject(@"E_OPEN", @"This file is no longer available.", error);
    return;
  }
  dispatch_async(dispatch_get_main_queue(), ^{
    UIViewController *presenter = RCTPresentedViewController();
    if (self->_viewer || self->_picker || !presenter.view.window || presenter.isBeingDismissed) {
      reject(@"E_OPEN", @"Cannot present file actions right now.", nil);
      return;
    }
    if ([op isEqual:@"share"]) {
      UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:@[file] applicationActivities:nil];
      sheet.popoverPresentationController.sourceView = presenter.view;
      sheet.popoverPresentationController.sourceRect = presenter.view.bounds;
      [presenter presentViewController:sheet animated:YES completion:^{ resolve(@"{}"); }];
      return;
    }
    if ([op isEqual:@"export"]) {
      UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForExportingURLs:@[file] asCopy:YES];
      self->_exportKey = RFSaveKey(attributes);
      [self presentPicker:picker resolve:resolve reject:reject];
      return;
    }
    UIDocumentInteractionController *viewer = [UIDocumentInteractionController interactionControllerWithURL:file];
    self->_viewer = viewer;
    viewer.delegate = self;
    CGRect bounds = presenter.view.bounds;
    CGRect anchor = CGRectMake(CGRectGetMidX(bounds), CGRectGetMidY(bounds), 1, 1);
    if ([viewer presentPreviewAnimated:YES] || [viewer presentOpenInMenuFromRect:anchor inView:presenter.view animated:YES]) {
      resolve(@"{}");
    } else {
      self->_viewer = nil;
      reject(@"E_OPEN", @"No installed app can open this file.", nil);
    }
  });
}

- (void)presentPickerForFolder:(BOOL)folder resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject
{
  UIViewController *presenter = RCTPresentedViewController();
  if (_picker || !presenter.view.window || presenter.isBeingDismissed) {
    reject(@"E_PICKER", @"Cannot present the file picker right now.", nil);
    return;
  }
  _choosingFolder = folder;
  UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
      initForOpeningContentTypes:@[folder ? UTTypeFolder : UTTypeData] asCopy:!folder];
  picker.allowsMultipleSelection = !folder;
  [self presentPicker:picker resolve:resolve reject:reject];
}

- (void)presentPicker:(UIDocumentPickerViewController *)picker resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject
{
  UIViewController *presenter = RCTPresentedViewController();
  _resolvePick = [resolve copy];
  _rejectPick = [reject copy];
  _picker = picker;
  _picker.delegate = self;
  _picker.presentationController.delegate = self;
  [presenter presentViewController:_picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls
{
  if (controller != _picker) return;
  RCTPromiseResolveBlock resolve = _resolvePick;
  RCTPromiseRejectBlock reject = _rejectPick;
  _resolvePick = nil;
  _rejectPick = nil;
  _picker = nil;
  if (_exportKey) {
    if (urls.count) [NSUserDefaults.standardUserDefaults setBool:YES forKey:_exportKey];
    _exportKey = nil;
    resolve(urls.count ? @"{\"saved\":true}" : @"{\"saved\":false}");
    return;
  }
  if (_choosingFolder) {
    _choosingFolder = NO;
    [self requestFolder:@{ @"op": @"folder" } selection:urls.firstObject resolve:resolve reject:reject];
    return;
  }

  dispatch_async(_worker, ^{
    NSError *error = nil;
    NSMutableArray<NSDictionary *> *files = [NSMutableArray array];
    for (NSURL *url in urls) {
      NSDictionary *details = [self stageFile:url keepSource:NO error:&error];
      if (!details) {
        [self clearPaths:[files valueForKey:@"path"]];
        reject(@"E_STAGE", @"Could not stage the selected file.", error);
        return;
      }
      [files addObject:details];
    }
    NSString *result = RFJSON(@{@"files": files}, &error);
    if (!result) {
      [self clearPaths:[files valueForKey:@"path"]];
      reject(@"E_JSON", @"Could not encode selected paths.", error);
      return;
    }
    resolve(result);
  });
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller
{
  [self documentPicker:controller didPickDocumentsAtURLs:@[]];
}

- (void)presentationControllerDidDismiss:(UIPresentationController *)presentationController
{
  if (presentationController.presentedViewController == _picker) {
    [self documentPickerWasCancelled:_picker];
  }
}

- (void)refreshProgress
{
  // A native poll would consume notices and received paths meant for JavaScript.
  char *output = ferry_request("{\"op\":\"progress\"}");
  if (!output) return;
  NSData *data = [NSData dataWithBytes:output length:strlen(output)];
  ferry_free(output);
  NSDictionary *snapshot = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
  [self publishTransfers:snapshot[@"transfers"] ?: @{}];
}

- (void)publishTransfers:(NSDictionary *)transfers
{
  dispatch_async(dispatch_get_main_queue(), ^{ [self->_transfers update:transfers]; });
}

- (void)invalidate
{
  RFTransferMonitor *monitor = _transfers;
  dispatch_async(dispatch_get_main_queue(), ^{ [monitor invalidate]; });
}

- (void)updateDiscovery:(NSString *)op response:(NSString *)response
{
  if ([op isEqual:@"start"] || [op isEqual:@"stop"]) {
    NSDictionary *identity = [NSJSONSerialization JSONObjectWithData:[response dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
    NSUInteger generation = ++_discoveryGeneration;
    _everyone = NO;
    dispatch_async(dispatch_get_main_queue(), ^{
      [self->_bonjour stop];
      self->_bonjour = nil;
      if (![identity[@"port"] intValue]) return;
      dispatch_queue_t worker = self->_worker;
      __weak RFFerry *weakSelf = self;
      self->_bonjour = [[RFBonjour alloc] initWithIdentity:identity event:^(NSDictionary *event) {
        dispatch_async(worker, ^{
          RFFerry *owner = weakSelf;
          if (!owner || owner->_discoveryGeneration != generation) return;
          NSString *message = RFJSON(event, NULL);
          if (!message) return;
          char *output = ferry_request(message.UTF8String);
          if (output) ferry_free(output);
        });
      }];
    });
  } else if ([op isEqual:@"refresh"]) {
    dispatch_async(dispatch_get_main_queue(), ^{ [self->_bonjour refresh]; });
  } else if ([op isEqual:@"poll"]) {
    // The engine also restores trusted-only visibility when the ten-minute timer expires.
    NSDictionary *snapshot = [NSJSONSerialization JSONObjectWithData:[response dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
    [self publishTransfers:snapshot[@"activity"][@"transfers"] ?: @{}];
    BOOL everyone = [snapshot[@"everyone"] boolValue];
    if (everyone == _everyone) return;
    _everyone = everyone;
    dispatch_async(dispatch_get_main_queue(), ^{ [self->_bonjour setEveryone:everyone]; });
  }
}

RCT_EXPORT_METHOD(request:(NSString *)input
                  resolver:(RCTPromiseResolveBlock)resolve
                  rejecter:(RCTPromiseRejectBlock)reject)
{
  dispatch_async(_worker, ^{
    NSData *json = [input dataUsingEncoding:NSUTF8StringEncoding];
    if (!json || (json.length && memchr(json.bytes, 0, json.length))) {
      reject(@"E_INPUT", @"Expected a UTF-8 JSON string without embedded nulls.", nil);
      return;
    }
    id request = [NSJSONSerialization JSONObjectWithData:json options:0 error:NULL];
    id op = [request isKindOfClass:NSDictionary.class] ? request[@"op"] : nil;
    if ([@"preferences" isEqual:op]) {
      NSDictionary *preferences = [NSUserDefaults.standardUserDefaults dictionaryForKey:RFPreferences] ?:
          @{@"enabled": @YES, @"name": @"", @"autoAccept": @NO};
      NSError *error = nil;
      NSString *result = RFJSON(preferences, &error);
      if (result) resolve(result);
      else reject(@"E_JSON", @"Could not encode preferences.", error);
      return;
    }
    if ([@"savePreferences" isEqual:op]) {
      if (!RFIsBoolean(request[@"enabled"]) || !RFIsBoolean(request[@"autoAccept"]) ||
          ![request[@"name"] isKindOfClass:NSString.class]) {
        reject(@"E_INPUT", @"Expected enabled, name and autoAccept preferences.", nil);
        return;
      }
      [NSUserDefaults.standardUserDefaults setObject:@{@"enabled": request[@"enabled"], @"name": request[@"name"],
                                                       @"autoAccept": request[@"autoAccept"]} forKey:RFPreferences];
      resolve(@"{}");
      return;
    }
    if ([@"folder" isEqual:op] || [@"resetFolder" isEqual:op] || [@"copyReceived" isEqual:op]) {
      [self requestFolder:request selection:nil resolve:resolve reject:reject];
      return;
    }
    if ([@"sharedFiles" isEqual:op]) {
      NSError *error = nil;
      NSString *result = [self takeSharedFiles:&error];
      if (result) resolve(result);
      else reject(@"E_SHARE", @"Could not import the shared files. Please share them again.", error);
      return;
    }
    if ([@"pick" isEqual:op] || [@"chooseFolder" isEqual:op]) {
      dispatch_async(dispatch_get_main_queue(), ^{
        [self presentPickerForFolder:[@"chooseFolder" isEqual:op] resolve:resolve reject:reject];
      });
      return;
    }
    if ([@"clear" isEqual:op]) {
      [self clearPaths:request[@"paths"]];
      resolve(@"{}");
      return;
    }
    if ([@"saved" isEqual:op]) {
      NSError *error = nil;
      NSURL *inbox = RFFolder(NSDocumentDirectory, &error);
      if (!inbox || ![request[@"paths"] isKindOfClass:NSArray.class]) {
        reject(@"E_SAVED", @"Cannot read saved file status.", error);
        return;
      }
      NSString *prefix = [inbox.URLByResolvingSymlinksInPath.path stringByAppendingString:@"/"];
      NSMutableArray *saved = [NSMutableArray array];
      for (NSString *path in request[@"paths"]) {
        if (![path isKindOfClass:NSString.class] || !path.isAbsolutePath) continue;
        NSURL *file = [NSURL fileURLWithPath:path].URLByResolvingSymlinksInPath;
        if (![file.path hasPrefix:prefix]) continue;
        NSDictionary *attributes = [NSFileManager.defaultManager attributesOfItemAtPath:file.path error:NULL];
        if (attributes && [NSUserDefaults.standardUserDefaults boolForKey:RFSaveKey(attributes)]) [saved addObject:path];
      }
      NSString *result = RFJSON(@{@"paths": saved}, &error);
      if (result) resolve(result);
      else reject(@"E_SAVED", @"Cannot encode saved file status.", error);
      return;
    }
    if ([@"open" isEqual:op] || [@"share" isEqual:op] || [@"export" isEqual:op]) {
      [self handleFile:request[@"path"] operation:op resolve:resolve reject:reject];
      return;
    }
    if ([@"inspect" isEqual:op]) {
      NSError *error = nil;
      NSString *result = [self inspectPaths:request[@"paths"] error:&error];
      if (result) resolve(result);
      else reject(@"E_INSPECT", @"Could not inspect received files.", error);
      return;
    }
    NSString *message = input;
    if ([@"start" isEqual:op]) {
      NSError *error = nil;
      message = [self startRequest:request error:&error];
      if (!message) {
        reject(@"E_START", @"Could not prepare RustyFerry storage.", error);
        return;
      }
    }
    char *output = ferry_request(message.UTF8String);
    NSString *response = output ? [NSString stringWithUTF8String:output] : nil;
    if (output) ferry_free(output);
    if (response) {
      [self updateDiscovery:op response:response];
      if ([@"stop" isEqual:op]) {
        [self publishTransfers:@{}];
      } else if ([@"send" isEqual:op] || [@"retry" isEqual:op] || [@"answer" isEqual:op] || [@"cancel" isEqual:op]) {
        [self refreshProgress];
      }
      resolve(response);
    } else reject(@"E_FERRY", @"RustyFerry returned no UTF-8 response.", nil);
  });
}

@end
