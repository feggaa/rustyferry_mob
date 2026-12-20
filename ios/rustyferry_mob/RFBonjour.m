#import "RFBonjour.h"
#import <arpa/inet.h>

static NSString *const RFService = @"_rustyfiles._udp.";

@interface RFBonjour () <NSNetServiceDelegate, NSNetServiceBrowserDelegate>
@end

@implementation RFBonjour {
  NSNetService *_publisher;
  NSNetServiceBrowser *_browser;
  NSMutableDictionary<NSString *, NSNetService *> *_services;
  void (^_event)(NSDictionary *);
  NSString *_name;
  BOOL _everyone;
}

- (instancetype)initWithIdentity:(NSDictionary *)identity event:(void (^)(NSDictionary *))event
{
  if ((self = [super init])) {
    _event = [event copy];
    _services = [NSMutableDictionary dictionary];
    _name = identity[@"name"];
    _publisher = [[NSNetService alloc] initWithDomain:@"local." type:RFService name:identity[@"id"]
                                                port:[identity[@"port"] intValue]];
    _publisher.delegate = self;
    [self updateAdvertisement];
    [_publisher publishWithOptions:NSNetServiceNoAutoRename];
    [self refresh];
  }
  return self;
}

- (void)updateAdvertisement
{
  NSDictionary *fields = @{@"id": _publisher.name, @"name": _name, @"os": @"ios", @"proto": @"1",
                           @"vis": _everyone ? @"everyone" : @"trusted"};
  NSMutableDictionary *txt = [NSMutableDictionary dictionary];
  for (NSString *key in fields) txt[key] = [fields[key] dataUsingEncoding:NSUTF8StringEncoding];
  [_publisher setTXTRecordData:[NSNetService dataFromTXTRecordDictionary:txt]];
}

- (void)setEveryone:(BOOL)everyone
{
  if (everyone == _everyone) return;
  _everyone = everyone;
  [self updateAdvertisement];
}

- (void)stopBrowsing
{
  _browser.delegate = nil;
  [_browser stop];
  _browser = nil;
  for (NSNetService *service in _services.allValues) {
    service.delegate = nil;
    [service stopMonitoring];
    [service stop];
  }
  [_services removeAllObjects];
}

- (void)refresh
{
  [self stopBrowsing];
  _browser = [[NSNetServiceBrowser alloc] init];
  _browser.delegate = self;
  [_browser searchForServicesOfType:RFService inDomain:@"local."];
}

- (void)stop
{
  [self stopBrowsing];
  _publisher.delegate = nil;
  [_publisher stop];
}

- (void)netServiceBrowser:(NSNetServiceBrowser *)browser didFindService:(NSNetService *)service moreComing:(BOOL)more
{
  if (browser != _browser || [service.name isEqual:_publisher.name] || _services[service.name]) return;
  _services[service.name] = service;
  service.delegate = self;
  [service resolveWithTimeout:5];
}

- (void)netServiceBrowser:(NSNetServiceBrowser *)browser didRemoveService:(NSNetService *)service moreComing:(BOOL)more
{
  if (browser != _browser) return;
  NSNetService *resolved = _services[service.name];
  resolved.delegate = nil;
  [resolved stopMonitoring];
  [resolved stop];
  [_services removeObjectForKey:service.name];
  _event(@{@"op": @"bonjour", @"id": service.name, @"port": @0, @"addrs": @[], @"txt": @{}});
}

- (void)netServiceDidResolveAddress:(NSNetService *)service
{
  if (_services[service.name] != service) return;
  [service startMonitoring];
  [self netService:service didUpdateTXTRecordData:service.TXTRecordData];
}

- (void)netService:(NSNetService *)service didUpdateTXTRecordData:(NSData *)data
{
  if (_services[service.name] != service || !data || service.port <= 0) return;
  NSDictionary *record = [NSNetService dictionaryFromTXTRecordData:data];
  NSMutableDictionary *txt = [NSMutableDictionary dictionary];
  for (NSString *key in @[@"id", @"name", @"os", @"proto", @"vis", @"link"]) {
    NSData *value = record[key];
    if ([value isKindOfClass:NSData.class]) txt[key] = [[NSString alloc] initWithData:value encoding:NSUTF8StringEncoding];
  }
  NSMutableArray *addresses = [NSMutableArray array];
  for (NSData *address in service.addresses) {
    const struct sockaddr *sa = address.bytes;
    if (address.length < sizeof(struct sockaddr)) continue;
    const void *ip;
    if (sa->sa_family == AF_INET && address.length >= sizeof(struct sockaddr_in)) {
      ip = &((const struct sockaddr_in *)sa)->sin_addr;
    } else if (sa->sa_family == AF_INET6 && address.length >= sizeof(struct sockaddr_in6)) {
      ip = &((const struct sockaddr_in6 *)sa)->sin6_addr;
    } else continue;
    char host[INET6_ADDRSTRLEN];
    if (inet_ntop(sa->sa_family, ip, host, sizeof(host))) [addresses addObject:[NSString stringWithUTF8String:host]];
  }
  _event(@{@"op": @"bonjour", @"id": service.name, @"port": @(service.port), @"addrs": addresses, @"txt": txt});
}

- (void)netService:(NSNetService *)service didNotResolve:(NSDictionary *)error
{
  if (_services[service.name] != service) return;
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
    if (self->_services[service.name] == service) [service resolveWithTimeout:5];
  });
}

- (void)netServiceBrowser:(NSNetServiceBrowser *)browser didNotSearch:(NSDictionary *)error
{
  if (browser == _browser) _event(@{@"op": @"bonjourerror", @"reason": @"Bonjour discovery failed. Allow Local Network access in Settings."});
}

- (void)netService:(NSNetService *)service didNotPublish:(NSDictionary *)error
{
  if (service == _publisher) _event(@{@"op": @"bonjourerror", @"reason": @"Could not advertise Ferry. Check Local Network access and reconnect."});
}

@end
