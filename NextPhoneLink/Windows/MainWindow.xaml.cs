using System.ComponentModel;
using System.IO;
using System.Text;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Threading;
namespace NextPhoneLink;
public partial class MainWindow : Window
{
    private LinkStore? store;
    private LinkServer? server;
    private ReceiveFolder? receiveFolder;
    private AiReview? ai;
    private readonly AncsLink ancs=new();
    private string? notificationDevice;
    private bool notificationConnecting,inventoryLoading;
    private DateTime nextNotificationReconnect=DateTime.MinValue;
    private PhoneApp[] usbApps=Array.Empty<PhoneApp>();
    private readonly HashSet<string> mutedApps=new(StringComparer.Ordinal);
    private record AppView(string AppId,string Name,string Version,string Source,string Mirror,System.Windows.Media.ImageSource? Icon){public string Initial=>string.IsNullOrWhiteSpace(Name)?"?":Name[..1].ToUpperInvariant();}
    private readonly Dictionary<string,System.Windows.Media.ImageSource> appIcons=new(StringComparer.OrdinalIgnoreCase);
    private string? iconCacheRoot,iconScope,manualIconDevice,previousAttachedIconDevice;
    private AppIconCache? iconCache;
    private DateTime nextInventory=DateTime.MinValue,nextIconLookup=DateTime.MinValue;
    private readonly Dictionary<string,DateTime> iconRetries=new(StringComparer.OrdinalIgnoreCase);
    
    private NoticeBanner? noticeBanner;
    private System.Drawing.Icon? trayBrand;
    private System.Windows.Media.ImageSource? AppIcon(PhoneApp app)=>AppIcon(app.AppId);
    private System.Windows.Media.ImageSource? AppIcon(string id){
        if(appIcons.TryGetValue(id,out var cached))return cached;
        var bytes=AppIconCache.IconBytes(usbApps.FirstOrDefault(a=>string.Equals(a.AppId,id,StringComparison.OrdinalIgnoreCase))?.IconBase64);
        if(bytes==null)return null;
        try{
            var bitmap=new System.Windows.Media.Imaging.BitmapImage();
            using var stream=new MemoryStream(bytes);
            bitmap.BeginInit();bitmap.CacheOption=System.Windows.Media.Imaging.BitmapCacheOption.OnLoad;bitmap.DecodePixelWidth=96;bitmap.StreamSource=stream;bitmap.EndInit();bitmap.Freeze();
            appIcons[id]=bitmap;return bitmap;
        }catch{return null;}
    }
    private string? IconDevice=>server?.PairedUsbId??manualIconDevice;
    private void ResetIconScope(){
        string? udid=IconDevice;
        string? scope=udid==null||iconCacheRoot==null?null:AppIconCache.ScopeKey(udid,notificationDevice??"");
        if(scope==iconScope)return;
        iconScope=scope;usbApps=Array.Empty<PhoneApp>();appIcons.Clear();iconRetries.Clear();
        previousAttachedIconDevice=null;nextInventory=DateTime.MinValue;nextIconLookup=DateTime.MinValue;
        iconCache=scope==null?null:new AppIconCache(Path.Combine(iconCacheRoot!,scope+".json"));
        if(iconCache!=null){
            try{usbApps=iconCache.Load();InventoryStatus.Text=$"{usbApps.Length} cached apps · {usbApps.Count(a=>AppIconCache.IconBytes(a.IconBase64)!=null)} original icons. Connect USB to refresh.";}
            catch(Exception ex){InventoryStatus.Text="Icon cache: "+ex.Message;}
        }
        UpdateNotificationViews();
    }
    private async Task StoreInventory(PhoneApp[] fetched,bool full,string scope){
        if(closing||scope!=iconScope||iconCache==null)return;
        usbApps=AppIconCache.Merge(usbApps,fetched,full);appIcons.Clear();
        UpdateNotificationViews();
        noticeBanner?.UpdateIcon(AppIcon(noticeBanner.AppId));
        var cache=iconCache;var snapshot=usbApps;
        try{await Task.Run(()=>cache.Save(snapshot),automationStop.Token);}
        catch(Exception ex)when(!closing){InventoryStatus.Text="Icon cache save: "+ex.Message;return;}
        if(!closing&&scope==iconScope)InventoryStatus.Text=$"{usbApps.Length} apps · {usbApps.Count(a=>AppIconCache.IconBytes(a.IconBase64)!=null)} original icons · automatically cached";
    }
    private async void TryRefreshAppIcons(){
        if(!ready||closing||inventoryLoading)return;
        ResetIconScope();
        var udid=IconDevice;var scope=iconScope;
        if(udid==null||scope==null||!usbProbeAvailable||!attachedUsbIds.Contains(udid,StringComparer.OrdinalIgnoreCase)){
            previousAttachedIconDevice=null;return;
        }
        if(!string.Equals(previousAttachedIconDevice,udid,StringComparison.OrdinalIgnoreCase)){
            previousAttachedIconDevice=udid;nextInventory=DateTime.MinValue;nextIconLookup=DateTime.MinValue;iconRetries.Clear();
        }
        var now=DateTime.UtcNow;
        string helper=Path.Combine(AppContext.BaseDirectory,"Inventory","NextPhoneInventory.exe");
        // Fetch missing notification icons first, even if installation proxy omitted the app.
        var missing=now>=nextIconLookup?ancs.Apps().FirstOrDefault(app=>AppIconCache.ValidId(app.AppId)&&AppIcon(app.AppId)==null&&(!iconRetries.TryGetValue(app.AppId,out var retry)||now>=retry)):null;
        if(missing==null&&now<nextInventory)return;
        inventoryLoading=true;
        try{
            if(missing!=null){
                nextIconLookup=now.AddSeconds(2);iconRetries[missing.AppId]=now.AddMinutes(5);
                var png=await UsbAppInventory.LoadIcon(helper,udid,missing.AppId,automationStop.Token);
                if(png!=null)await StoreInventory(new[]{missing with{IconBase64=png}},false,scope);
            }else{
                nextInventory=now.AddMinutes(15);
                InventoryStatus.Text="Synchronizing original app icons from your trusted iPhone…";
                var fetched=await UsbAppInventory.Load(helper,udid,automationStop.Token);
                if(fetched.Length==0)throw new IOException("No installed apps returned.");
                await StoreInventory(fetched,true,scope);
            }
        }catch(OperationCanceledException)when(closing){}
        catch(Exception ex){if(!closing&&scope==iconScope){InventoryStatus.Text="Icon sync: "+ex.Message+" · cached icons retained";if(missing==null)nextInventory=DateTime.UtcNow.AddSeconds(30);}}
        finally{inventoryLoading=false;}
    }
    private void FilterApps(object sender,RoutedEventArgs e)=>UpdateNotificationViews();
    private bool reviewing,usbEnabled,folderSyncEnabled,folderScanRunning,autoAiRunning;
    private string? folderSyncFlag,usbDisabledFlag,notificationDevicePath,deleteSyncFlag;
    private string? selectedAddress;
    private bool filteringNotices,deleteSyncEnabled;
    private CancellationTokenSource? mirrorCancel;
    private Task? mirrorTask;
    private PhonePreviewWindow? phonePreview;
    private volatile bool liveMirror;
    private volatile bool waitingForLive;
    private int mirrorProbeRequested;
    private bool mirrorRendering;
    private long presentedSince;
    private int presentedFrames;
    private double presentedFps;
    private sealed record MirrorFrame(System.Windows.Media.Imaging.BitmapSource Bitmap,double CaptureMs,double DecodeMs,double Fps,long Timestamp);
    private MirrorFrame? pendingFrame,shownFrame;
    private long lastMirrorStatus;
    private string? clipboardNotice;
    private DateTime clipboardNoticeUntil;
    private record NoticeApp(string Id,string Name);
    private record NoticeView(PhoneNotice Notice,System.Windows.Media.ImageSource? Icon){public string App=>Notice.App;public string Title=>Notice.Title;public string Message=>Notice.Message;public DateTime Received=>Notice.Received;public string Initial=>string.IsNullOrEmpty(App)?"?":App[..1].ToUpperInvariant();}
    private DateTime nextFolderScan=DateTime.MinValue,nextAiCheck=DateTime.MinValue;
    private readonly Dictionary<string,DateTime> aiRetry=new();
    private readonly CancellationTokenSource automationStop=new();
    private bool autoSaveRunning;
    private System.Windows.Forms.NotifyIcon? tray;
    private readonly HashSet<string> receivedSeen=new();
    private bool receiptBaseline;
    private string? lastSignalStamp;
    private DateTime nextSignal=DateTime.MinValue;
    private FileRow[] previousRows=Array.Empty<FileRow>();
    private GridView? fileDetailsView;
    private ItemsPanelTemplate? fileListPanel;
    private string? fileViewPath,dragCachePath,dragFileId;
    private Point fileDragOrigin;
    private bool outgoingFileDrag;
    private const string OwnDragFormat="NextPhoneLink.InternalFileDrag";
    private DateTime nextAutoSave=DateTime.MinValue;
    private readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromSeconds(1) };
    private string? editing;
    private bool refreshing, ready, closing;
    public MainWindow() { InitializeComponent(); }
    private async void OnLoaded(object sender, RoutedEventArgs e)
    {
        try {
            string folder = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "NextPhoneLink");
            Directory.CreateDirectory(folder); store = new LinkStore(Path.Combine(folder, "items.json"));
            fileDetailsView=FileRows.View as GridView;
            fileListPanel=FileRows.ItemsPanel;
            fileViewPath=Path.Combine(folder,"file-view.txt");
            dragCachePath=Path.Combine(folder,"drag-exports");
            try{
                FileViewMode.SelectedIndex=File.Exists(fileViewPath)&&File.ReadAllText(fileViewPath).Trim()=="icons"?1:0;
                FileHub.CleanDragExports(dragCachePath);
            }catch(Exception ex){Footer.Text="File view settings: "+ex.Message;}
            server = new LinkServer(folder, store);
            receiveFolder=new ReceiveFolder(Path.Combine(folder,"receive-folder.json"));
            ai=new AiReview(Path.Combine(folder,"ai-settings.json"));
            if(!string.IsNullOrEmpty(ai.ApiKey)||File.Exists(Path.Combine(folder,"ai-settings.json")))Footer.Text=ai.CredentialStatus;
            folderSyncFlag=Path.Combine(folder,"folder-sync.enabled");folderSyncEnabled=File.Exists(folderSyncFlag);
            UpdateReceivePath();
            store.Changed += () => Dispatcher.BeginInvoke(new Action(RefreshItems));
            RefreshItems(); LoadAddresses();
            usbDisabledFlag=Path.Combine(folder,"usb.disabled");
            notificationDevicePath=Path.Combine(folder,"notification-device.txt");
            iconCacheRoot=Path.Combine(folder,"app-icons");
            deleteSyncFlag=Path.Combine(folder,"delete-sync.enabled");deleteSyncEnabled=File.Exists(deleteSyncFlag);
            if(!File.Exists(usbDisabledFlag)){server.StartUsb();usbEnabled=true;}
            if(File.Exists(notificationDevicePath))notificationDevice=File.ReadAllText(notificationDevicePath).Trim();
            if(string.IsNullOrWhiteSpace(notificationDevice))notificationDevice=null;
            try{await server.StartBluetooth();}catch(Exception ex){Footer.Text="Bluetooth file link: "+ex.Message;}
            try{trayBrand=NoticeBanner.CreateBrandIcon();}catch{}
            tray=new System.Windows.Forms.NotifyIcon{Icon=trayBrand??System.Drawing.SystemIcons.Application,Text="Next Phone Link",Visible=true};
            tray.DoubleClick+=(_,_)=>Dispatcher.BeginInvoke(new Action(()=>{WindowState=WindowState.Normal;Activate();}));
            ancs.Changed+=()=>Dispatcher.BeginInvoke(new Action(UpdateNotificationViews));
            ancs.Received+=notice=>Dispatcher.BeginInvoke(new Action(()=>ShowPhoneNotice(notice)));
            ready = true; CopyPair.IsEnabled = true; Status.Text = "Ready · waiting for iPhone";
            timer.Tick += (_, _) => { ProbeConnections(); UpdateStatus(); RefreshFiles(); TryAutoSave(); TryFolderSync(); TryAutoAI(); TryReconnectNotifications(); TryRefreshAppIcons(); }; RefreshFiles(); TryAutoSave(); UpdateStatus(); UpdateNotificationViews(); timer.Start(); ResetIconScope(); ProbeConnections(); TryReconnectNotifications(); TryRefreshAppIcons();
        } catch (Exception ex) { Status.Text = "Unable to start"; Footer.Text = ex.Message; }
    }
    private string[] attachedUsbIds=Array.Empty<string>();
    private bool usbProbeRunning,usbProbeAvailable,bleRetryRunning;
    private DateTime nextUsbProbe=DateTime.MinValue,nextBleRetry=DateTime.MinValue;
    private async void ProbeConnections(){
        if(closing||server==null)return;
        if(!usbProbeRunning&&DateTime.UtcNow>=nextUsbProbe){
            usbProbeRunning=true;nextUsbProbe=DateTime.UtcNow.AddMilliseconds(500);
            try{attachedUsbIds=await UsbLink.AttachedDeviceIds(automationStop.Token);usbProbeAvailable=true;}
            catch{attachedUsbIds=Array.Empty<string>();usbProbeAvailable=false;}
            finally{usbProbeRunning=false;if(!closing)UpdateStatus();}
        }
        if(!closing&&!bleRetryRunning&&DateTime.UtcNow>=nextBleRetry&&!server.BluetoothStatus.StartsWith("Bluetooth: Started")){
            bleRetryRunning=true;nextBleRetry=DateTime.UtcNow.AddSeconds(15);
            try{await server.StartBluetooth();}catch(Exception ex){if(!closing)Footer.Text="Bluetooth: "+ex.Message;}
            finally{bleRetryRunning=false;}
        }
    }
    private void UpdateStatus() {
        if (!ready || server == null) return;
        var contact = server.LastContact;
        bool recent=contact.HasValue&&(DateTime.UtcNow-contact.Value).TotalSeconds<12;
        bool cableKnown=usbProbeAvailable&&server.PairedUsbId is string paired&&attachedUsbIds.Contains(paired,StringComparer.OrdinalIgnoreCase);
        bool usbLive=usbEnabled&&server.UsbStatus=="USB connected"&&server.LastUsbContact is DateTime usbContact&&(DateTime.UtcNow-usbContact).TotalSeconds<12&&(!usbProbeAvailable||cableKnown);
        bool btLive=recent&&server.Transport=="Bluetooth";
        bool wifiLive=recent&&server.Transport=="Wi-Fi"&&server.WiFiStatus.StartsWith("Wi-Fi listening");
        Status.Text=usbLive?"Connected · USB · Live sync":btLive?"Connected · Bluetooth · Live sync":wifiLive?"Connected · Wi-Fi · Live sync":cableKnown?"USB connected · app sync paused":usbProbeAvailable&&attachedUsbIds.Length>0?"USB device attached · waiting for authenticated app":server.HasPairedUsb||contact!=null?"Paired · reconnecting automatically":"Ready · waiting for iPhone";
        ConnectionDot.Fill=new System.Windows.Media.SolidColorBrush((usbLive||btLive||wifiLive||cableKnown)?System.Windows.Media.Color.FromRgb(22,134,90):System.Windows.Media.Color.FromRgb(211,155,64));
        AutomationStatus.Text=(ai?.Config.AutoReview==true?"Automatic AI review enabled":"Automatic AI review off")+"  ·  "+(string.IsNullOrEmpty(ai?.ApiKey)?"API not configured":"API key saved")+(folderSyncEnabled?"  ·  Live folder sync enabled":"");
        LastSync.Text = contact is null ? "No sync yet" : "Last sync · " + contact.Value.ToLocalTime().ToString("g");
        UsbSummary.Text=!usbEnabled?"Off":usbLive?"Connected · syncing":cableKnown?"Cable detected · waiting for app":usbProbeAvailable&&attachedUsbIds.Length>0?"Attached · verify pairing":!usbProbeAvailable&&server.UsbStatus.Contains("Service unavailable")?"Driver unavailable":server.HasPairedUsb?"Paired · cable not detected":"Waiting for iPhone";
        UsbSummary.ToolTip=server.UsbStatus;
        WifiSummary.Text=server.WiFiStatus.StartsWith("Wi-Fi listening")?(server.Transport=="Wi-Fi"&&recent?"Connected":"Enabled"):"Off";
        WifiSummary.ToolTip=server.WiFiStatus;
        NotificationSummary.Text=(btLive?"File sync active":server.BluetoothStatus.StartsWith("Bluetooth: Started")?"File link ready":"File link reconnecting")+(ancs.Connected?" · Alerts on":"");
        NotificationSummary.ToolTip=server.BluetoothStatus+" · Notifications: "+ancs.Status;
        UsbSummary.Foreground=(usbLive||cableKnown)?System.Windows.Media.Brushes.SeaGreen:System.Windows.Media.Brushes.DimGray;
        NotificationSummary.Foreground=(btLive||ancs.Connected)?System.Windows.Media.Brushes.SeaGreen:System.Windows.Media.Brushes.DimGray;
    }
    private void LoadAddresses(){var ips=LinkServer.Addresses();if(selectedAddress==null||!ips.Contains(selectedAddress))selectedAddress=ips.FirstOrDefault();}
    private void RefreshDashboard(object sender,RoutedEventArgs e){UpdateStatus();RefreshFiles();UpdateNotificationViews();TryAutoSave();TryFolderSync();nextNotificationReconnect=DateTime.MinValue;TryReconnectNotifications();Footer.Text="Dashboard refreshed · iPhone sync runs automatically while active.";}
    private async Task SetUSB(bool enabled){
        if(server==null||enabled==usbEnabled)return;
        if(enabled){server.StartUsb();usbEnabled=true;if(usbDisabledFlag!=null)File.Delete(usbDisabledFlag);}
        else{await server.StopUsb();usbEnabled=false;if(usbDisabledFlag!=null)File.WriteAllText(usbDisabledFlag,"disabled");}
        UpdateStatus();
    }
    private bool cablePairing;
    private async void PairCable(object sender,RoutedEventArgs e){
        if(server==null||cablePairing)return;
        cablePairing=true;
        try{
            var ids=await UsbLink.AttachedDeviceIds(automationStop.Token);
            if(ids.Length!=1)throw new IOException("Connect exactly one trusted iPhone by USB.");
            if(!usbEnabled)await SetUSB(true);
            Footer.Text="Open Settings → Pair via USB on the iPhone.";
            await UsbPairing.Pair(ids[0],server.PairingCode(selectedAddress??"127.0.0.1"),code=>
                MessageBox.Show(this,"Confirm the same code on the unlocked iPhone:\n\n"+code+"\n\nApprove on iPhone, then select Yes here.","Verify USB pairing",MessageBoxButton.YesNo,MessageBoxImage.Question)==MessageBoxResult.Yes,automationStop.Token);
            server.RememberUsbDevice(ids[0]);nextUsbProbe=DateTime.MinValue;ProbeConnections();
            Footer.Text="USB pairing saved on iPhone. No QR needed.";
        }catch(OperationCanceledException){Footer.Text="USB pairing cancelled or expired.";}
        catch(Exception ex){Footer.Text="USB pairing: "+ex.Message;}
        finally{cablePairing=false;}
    }
    private void ShowPairQr(object sender,RoutedEventArgs e){
        if(server==null)return;
        var code=server.PairingCode(selectedAddress??"127.0.0.1");
        try{
            using var qrData=QRCoder.QRCodeGenerator.GenerateQrCode(code,QRCoder.QRCodeGenerator.ECCLevel.M);
            using var qr=new QRCoder.PngByteQRCode(qrData);
            var bitmap=new System.Windows.Media.Imaging.BitmapImage();
            using(var stream=new MemoryStream(qr.GetGraphic(8))){bitmap.BeginInit();bitmap.CacheOption=System.Windows.Media.Imaging.BitmapCacheOption.OnLoad;bitmap.StreamSource=stream;bitmap.EndInit();}
            var dialog=new Window{Title="Pair your iPhone",Owner=this,Width=440,SizeToContent=SizeToContent.Height,WindowStartupLocation=WindowStartupLocation.CenterOwner,ResizeMode=ResizeMode.NoResize};
            var panel=new StackPanel{Margin=new Thickness(22)};
            panel.Children.Add(new TextBlock{Text="Scan with Next Phone Link on your iPhone",FontSize=19,FontWeight=FontWeights.SemiBold,TextWrapping=TextWrapping.Wrap});
            panel.Children.Add(new Image{Source=bitmap,Width=320,Height=320,Margin=new Thickness(0,12,0,8)});
            panel.Children.Add(new TextBlock{Text="This QR contains your private pairing credential. Keep it private. Bluetooth notification sharing is enabled separately through Windows Bluetooth settings.",TextWrapping=TextWrapping.Wrap,Margin=new Thickness(0,0,0,12)});
            var copy=new Button{Content="Copy manual pairing code"};copy.Click+=(_,_)=>CopyCode(sender,e);panel.Children.Add(copy);
            var close=new Button{Content="Done",Margin=new Thickness(0,8,0,0),IsCancel=true};panel.Children.Add(close);
            dialog.Content=panel;dialog.ShowDialog();
        }catch(Exception ex){Footer.Text=ex.Message;}
    }
    private async void ConnectNotifications(object sender,RoutedEventArgs e){
        if(notificationConnecting||closing)return;
        notificationConnecting=true;
        try{
            // An already authorized ANCS device is reused without showing a second pairing dialog.
            if(notificationDevice!=null){
                nextNotificationReconnect=DateTime.UtcNow.AddSeconds(30);
                await ancs.Connect(notificationDevice);
                if(ancs.Connected)return;
            }
            var devices=await AncsLink.PairedDevices();
            var dialog=new Window{Title="Select your paired iPhone",Owner=this,Width=500,SizeToContent=SizeToContent.Height,WindowStartupLocation=WindowStartupLocation.CenterOwner,ResizeMode=ResizeMode.NoResize};
            var panel=new StackPanel{Margin=new Thickness(20)};
            panel.Children.Add(new TextBlock{Text="Pair your iPhone in Windows Bluetooth settings, then enable Share System Notifications in the iPhone Bluetooth device details. Only select your own device. Notification content stays in memory on this PC, and may appear on the desktop if banners are enabled.",TextWrapping=TextWrapping.Wrap,Margin=new Thickness(0,0,0,12)});
            var settings=new Button{Content="Open Windows Bluetooth settings",Margin=new Thickness(0,0,0,10)};
            settings.Click+=(_,_)=>{try{System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo{FileName="ms-settings:bluetooth",UseShellExecute=true});}catch{}};
            panel.Children.Add(settings);
            var list=new ComboBox{ItemsSource=devices,DisplayMemberPath="Name",Margin=new Thickness(0,0,0,12),SelectedIndex=-1};panel.Children.Add(list);
            var ok=new Button{Content="Enable notifications for selected device",IsDefault=true,IsEnabled=false};
            list.SelectionChanged+=(_,_)=>ok.IsEnabled=list.SelectedItem!=null;
            ok.Click+=(_,_)=>dialog.DialogResult=true;panel.Children.Add(ok);dialog.Content=panel;
            if(dialog.ShowDialog()!=true||list.SelectedItem is not Windows.Devices.Enumeration.DeviceInformation chosen)return;
            notificationDevice=chosen.Id;if(notificationDevicePath!=null)File.WriteAllText(notificationDevicePath,chosen.Id);mutedApps.Clear();ResetIconScope();nextNotificationReconnect=DateTime.UtcNow.AddSeconds(20);
            await ancs.Connect(notificationDevice);
        }catch(Exception ex){AncsStatus.Text=ex.Message;}
        finally{notificationConnecting=false;}
    }
    private async void TryReconnectNotifications(){
        if(closing||notificationConnecting||notificationDevice==null||ancs.Connected||DateTime.UtcNow<nextNotificationReconnect)return;
        nextNotificationReconnect=DateTime.UtcNow.AddSeconds(30);notificationConnecting=true;
        try{await ancs.Connect(notificationDevice);}finally{notificationConnecting=false;}
    }
    private void DisconnectNotifications(object sender,RoutedEventArgs e){notificationDevice=null;try{if(notificationDevicePath!=null)File.Delete(notificationDevicePath);}catch(Exception ex){Footer.Text=ex.Message;}ancs.Disconnect();noticeBanner?.Close();noticeBanner=null;mutedApps.Clear();ResetIconScope();UpdateNotificationViews();}
    private void ClearNotifications(object sender,RoutedEventArgs e)=>ancs.Clear();
    private void ShowPhoneNotice(PhoneNotice notice){
        if(closing||notificationDevice==null||mutedApps.Contains(notice.AppId)||NoticeBanners.IsChecked!=true)return;
        // Do not display private message text in a desktop banner.
        noticeBanner?.Close();
        noticeBanner=new NoticeBanner(notice.AppId,notice.App,AppIcon(notice.AppId),()=>{WindowState=WindowState.Normal;Activate();Workspace.SelectedIndex=1;});
        noticeBanner.Show();
        TryRefreshAppIcons();
    }
    private void FilterNotifications(object sender,TextChangedEventArgs e)=>UpdateNotificationViews();
    private void FilterNoticeApp(object sender,SelectionChangedEventArgs e){if(!filteringNotices)UpdateNotificationViews();}
    private void UpdateNotificationViews(){
        if(closing||NoticeRows==null||AppRows==null||AncsStatus==null||NoticeSearch==null||AppSearch==null)return;
        AncsStatus.Text=ancs.Status+" · independent of USB / Wi-Fi file transfers";
        string query=NoticeSearch.Text.Trim();
        bool Match(string x,string q)=>x.Contains(q,StringComparison.OrdinalIgnoreCase);
        var snapshot=ancs.Snapshot();
        var appChoice=(NoticeAppFilter?.SelectedItem as NoticeApp)?.Id??"";
        var noticesApps=new[]{new NoticeApp("","All apps")}.Concat(snapshot.GroupBy(n=>n.AppId).Select(g=>new NoticeApp(g.Key,g.First().App)).OrderBy(a=>a.Name)).ToArray();
        if(NoticeAppFilter!=null){filteringNotices=true;try{NoticeAppFilter.ItemsSource=noticesApps;NoticeAppFilter.SelectedItem=noticesApps.FirstOrDefault(a=>a.Id==appChoice)??noticesApps[0];}finally{filteringNotices=false;}appChoice=(NoticeAppFilter.SelectedItem as NoticeApp)?.Id??"";}
        var selectedNotice=(NoticeRows.SelectedItem as NoticeView)?.Notice.Id;
        var noticeViews=snapshot.Where(n=>!mutedApps.Contains(n.AppId)&&(appChoice==""||n.AppId==appChoice)&&(Match(n.App,query)||Match(n.Title,query)||Match(n.Message,query))).Select(n=>new NoticeView(n,AppIcon(n.AppId))).ToArray();
        NoticeRows.ItemsSource=noticeViews;NoticeRows.SelectedItem=noticeViews.FirstOrDefault(n=>n.Notice.Id==selectedNotice);
        var selected=(AppRows.SelectedItem as AppView)?.AppId;
        var apps=usbApps.Concat(ancs.Apps()).DistinctBy(a=>a.AppId,StringComparer.OrdinalIgnoreCase)
            .Where(a=>ShowSystemApps?.IsChecked==true||a.Source!="USB inventory"||a.ApplicationType=="User"||!string.IsNullOrWhiteSpace(a.IconBase64))
            .OrderBy(a=>a.Name).Where(a=>Match(a.Name,AppSearch.Text)||Match(a.AppId,AppSearch.Text))
            .Select(a=>new AppView(a.AppId,a.Name,a.Version,a.Source,mutedApps.Contains(a.AppId)?"Muted":"Enabled",AppIcon(a))).ToArray();
        AppRows.ItemsSource=apps;AppRows.SelectedItem=apps.FirstOrDefault(a=>a.AppId==selected);
    }
    private void ToggleAppMute(object sender,RoutedEventArgs e){if(AppRows.SelectedItem is AppView app){if(!mutedApps.Add(app.AppId))mutedApps.Remove(app.AppId);UpdateNotificationViews();}}
    private void OpenNotification(object sender,System.Windows.Input.MouseButtonEventArgs e)=>OpenSelectedNotice();
    private void OpenNotificationButton(object sender,RoutedEventArgs e)=>OpenSelectedNotice();
    private void OpenSelectedNotice(){
        if(NoticeRows.SelectedItem is not NoticeView view)return;
        var notice=view.Notice;
        var dialog=new Window{Title=notice.App+" · Notification",Owner=this,Width=580,MinHeight=440,SizeToContent=SizeToContent.Height,WindowStartupLocation=WindowStartupLocation.CenterOwner,Background=System.Windows.Media.Brushes.White};
        var panel=new StackPanel{Margin=new Thickness(20)};
        var heading=new StackPanel{Orientation=Orientation.Horizontal,Margin=new Thickness(0,0,0,8)};
        if(view.Icon!=null)heading.Children.Add(new Image{Source=view.Icon,Width=34,Height=34,Margin=new Thickness(0,0,10,0)});
        heading.Children.Add(new TextBlock{Text=notice.App+" · "+notice.Received.ToString("g"),Foreground=System.Windows.Media.Brushes.SteelBlue,VerticalAlignment=VerticalAlignment.Center});panel.Children.Add(heading);
        panel.Children.Add(new TextBlock{Text=notice.Title,FontSize=19,FontWeight=FontWeights.SemiBold,TextWrapping=TextWrapping.Wrap});
        var body=new TextBox{Text=notice.Message,IsReadOnly=true,TextWrapping=TextWrapping.Wrap,AcceptsReturn=true,MaxHeight=190,MinHeight=65,VerticalScrollBarVisibility=ScrollBarVisibility.Auto,BorderThickness=new Thickness(0),Margin=new Thickness(0,6,0,12)};
        panel.Children.Add(body);
        panel.Children.Add(new TextBlock{Text="Reply draft",FontWeight=FontWeights.SemiBold});
        var reply=new TextBox{AcceptsReturn=true,TextWrapping=TextWrapping.Wrap,MinHeight=100,MaxHeight=160,VerticalScrollBarVisibility=ScrollBarVisibility.Auto,Padding=new Thickness(8),Margin=new Thickness(0,6,0,8)};panel.Children.Add(reply);
        var message=new TextBlock{Text="iOS notification sharing does not support sending typed replies. Copy your draft or transfer it to your iPhone as a shared item, then paste it into the original conversation.",TextWrapping=TextWrapping.Wrap,Foreground=System.Windows.Media.Brushes.DimGray,Margin=new Thickness(0,0,0,10)};panel.Children.Add(message);
        var buttons=new WrapPanel();panel.Children.Add(buttons);
        var copy=new Button{Content="Copy reply draft"};copy.Click+=(_,_)=>{try{if(reply.Text.Trim().Length>0){Clipboard.SetText(reply.Text);message.Text="Draft copied. Not sent.";}}catch(Exception ex){message.Text=ex.Message;}};buttons.Children.Add(copy);
        var send=new Button{Content="Transfer draft to iPhone"};
        send.Click+=(_,_)=>{
            try{
                if(store==null||server==null||string.IsNullOrWhiteSpace(reply.Text))return;
                if(Encoding.UTF8.GetByteCount(reply.Text)>4096)throw new InvalidDataException("Draft exceeds 4096 bytes.");
                store.Save(server.Device,null,reply.Text,false);RefreshItems();message.Text="Draft queued as a shared item. Open the original app on iPhone to paste and send.";
            }catch(Exception ex){message.Text=ex.Message;}
        };buttons.Children.Add(send);
        if(!string.IsNullOrWhiteSpace(notice.PositiveAction)||!string.IsNullOrWhiteSpace(notice.NegativeAction)){
            panel.Children.Add(new TextBlock{Text="Actions supplied by iPhone",FontWeight=FontWeights.SemiBold,Margin=new Thickness(0,16,0,6)});
            var actions=new WrapPanel();panel.Children.Add(actions);
            void AddAction(string label,byte id){
                if(string.IsNullOrWhiteSpace(label))return;
                var button=new Button{Content=label};actions.Children.Add(button);
                button.Click+=async(_,_)=>{
                    if(MessageBox.Show(dialog,"Perform the iPhone notification action \""+label+"\"?","Confirm iPhone action",MessageBoxButton.YesNo)!=MessageBoxResult.Yes)return;
                    actions.IsEnabled=false;
                    try{await ancs.PerformAction(notice,id);message.Text="Action request accepted by iPhone. Check the phone for the result.";}
                    catch(Exception ex){message.Text=ex.Message;actions.IsEnabled=true;}
                };
            }
            AddAction(notice.PositiveAction,0);AddAction(notice.NegativeAction,1);
        }
        var close=new Button{Content="Close",IsCancel=true,HorizontalAlignment=HorizontalAlignment.Right,Margin=new Thickness(0,12,0,0)};panel.Children.Add(close);
        dialog.Content=new ScrollViewer{Content=panel,VerticalScrollBarVisibility=ScrollBarVisibility.Auto};dialog.MaxHeight=SystemParameters.WorkArea.Height-40;dialog.ShowDialog();
    }
    private async void LoadUsbApps(object sender,RoutedEventArgs e){
        if(inventoryLoading||closing)return;
        try{
            var ids=await UsbLink.AttachedDeviceIds(automationStop.Token);
            attachedUsbIds=ids;usbProbeAvailable=true;
            if(ids.Length==0){InventoryStatus.Text="Connect and trust your iPhone by USB; cached icons remain available.";return;}
            if(server?.PairedUsbId is string saved){
                if(!ids.Contains(saved,StringComparer.OrdinalIgnoreCase)){InventoryStatus.Text="Connect the saved paired iPhone by USB to refresh its icons.";return;}
            }else{
                if(ids.Length!=1){InventoryStatus.Text="Connect only your iPhone or pair it through Next Phone Link first.";return;}
                if(MessageBox.Show(this,"Use the attached trusted iPhone to cache its app icons?","Confirm icon source",MessageBoxButton.YesNo)!=MessageBoxResult.Yes)return;
                manualIconDevice=ids[0];
            }
            ResetIconScope();iconRetries.Clear();nextInventory=DateTime.MinValue;nextIconLookup=DateTime.MinValue;
            TryRefreshAppIcons();
        }catch(Exception ex){InventoryStatus.Text="USB app icons: "+ex.Message;}
    }
    private void CopyCode(object sender, RoutedEventArgs e) {
        if (server == null) return; var ip = selectedAddress ?? "127.0.0.1";
        try { Clipboard.SetText(server.PairingCode(ip)); Footer.Text = "Pairing code copied. Transfer it privately to your iPhone; it grants access to shared items."; }
        catch (Exception ex) { Footer.Text = ex.Message; }
    }
    private void RefreshFiles() {
        if(server==null)return;
        try {
            var all=server.Files.Rows();
            if(DateTime.UtcNow>=nextSignal){
                nextSignal=DateTime.UtcNow.AddSeconds(2);
                var stamp=string.Join("|",all.Where(x=>x.Direction=="To iPhone"||x.Available).OrderBy(x=>x.Id).Select(x=>x.Id+":"+x.Name))+":"+
                    string.Join("|",store?.Snapshot().Select(x=>x.Id+":"+x.Revision+":"+x.Author)??Enumerable.Empty<string>());
                if(lastSignalStamp!=null&&lastSignalStamp!=stamp)_=server.SignalBluetoothChange();
                lastSignalStamp=stamp;
            }
            var completed=all.Where(r=>r.Direction=="From iPhone"&&r.Available).ToArray();
            foreach(var row in completed)if(receivedSeen.Add(row.Id)&&receiptBaseline){
                tray?.ShowBalloonTip(4000,"File received from iPhone",row.Name,System.Windows.Forms.ToolTipIcon.Info);
                Footer.Text="Received · "+row.Name;
            }
            receiptBaseline=true;
            var rows=server.Files.LiveRows(receiveFolder?.Folder);
            if(previousRows.SequenceEqual(rows))return;
            previousRows=rows;ApplyFileFilter();
        }catch(Exception ex){Footer.Text=ex.Message;}
    }
    private void ChangeFileView(object sender,SelectionChangedEventArgs e){
        if(FileRows==null||FileViewMode==null||fileDetailsView==null||fileViewPath==null)return;
        var selected=FileRows.SelectedItem;
        bool icons=FileViewMode.SelectedIndex==1;
        if(icons){
            FileRows.View=null;
            FileRows.ItemTemplate=(DataTemplate)FindResource("FileIconTemplate");
            FileRows.ItemsPanel=(ItemsPanelTemplate)FindResource("FileIconPanel");
            ScrollViewer.SetHorizontalScrollBarVisibility(FileRows,ScrollBarVisibility.Disabled);
            ScrollViewer.SetCanContentScroll(FileRows,false);
        }else{
            FileRows.ClearValue(ItemsControl.ItemTemplateProperty);
            if(fileListPanel!=null)FileRows.ItemsPanel=fileListPanel;
            else FileRows.ClearValue(ItemsControl.ItemsPanelProperty);
            ScrollViewer.SetHorizontalScrollBarVisibility(FileRows,ScrollBarVisibility.Auto);
            ScrollViewer.SetCanContentScroll(FileRows,true);
            FileRows.View=fileDetailsView;
        }
        FileRows.SelectedItem=selected;
        if(selected!=null)FileRows.ScrollIntoView(selected);
        try{File.WriteAllText(fileViewPath+".tmp",icons?"icons":"list");File.Move(fileViewPath+".tmp",fileViewPath,true);}
        catch(Exception ex){Footer.Text="Could not save file view: "+ex.Message;}
    }
    private void FileDragStart(object sender,System.Windows.Input.MouseButtonEventArgs e){
        dragFileId=null;
        if(e.ClickCount!=1||outgoingFileDrag||e.OriginalSource is not DependencyObject source)return;
        if(ItemsControl.ContainerFromElement(FileRows,source) is ListViewItem { Content: FileRow row }){
            dragFileId=row.Id;
            fileDragOrigin=e.GetPosition(FileRows);
        }
    }
    private void FileDragEnd(object sender,System.Windows.Input.MouseButtonEventArgs e)=>dragFileId=null;
    private void FileDragMove(object sender,System.Windows.Input.MouseEventArgs e){
        if(e.LeftButton!=System.Windows.Input.MouseButtonState.Pressed){dragFileId=null;return;}
        if(outgoingFileDrag||dragFileId==null||server==null||dragCachePath==null)return;
        var point=e.GetPosition(FileRows);
        if(Math.Abs(point.X-fileDragOrigin.X)<SystemParameters.MinimumHorizontalDragDistance&&Math.Abs(point.Y-fileDragOrigin.Y)<SystemParameters.MinimumVerticalDragDistance)return;
        var id=dragFileId;dragFileId=null;
        if(FileRows.SelectedItem is not FileRow row||row.Id!=id)return;
        try{
            string path=server.Files.ResolveDragPath(row,dragCachePath);
            var data=new System.Windows.DataObject();
            data.SetData(System.Windows.DataFormats.FileDrop,new[]{path});
            data.SetData(OwnDragFormat,true);
            outgoingFileDrag=true;
            e.Handled=true;
            // Advertise copy only: moving a sync-folder original could create a deletion tombstone.
            var effect=System.Windows.DragDrop.DoDragDrop(FileRows,data,System.Windows.DragDropEffects.Copy);
            if(effect==System.Windows.DragDropEffects.Copy)Footer.Text="Copied / attached · "+row.Name;
        }catch(Exception ex){Footer.Text="Drag file: "+ex.Message;}
        finally{outgoingFileDrag=false;DropArea.BorderBrush=System.Windows.Media.Brushes.Transparent;}
    }
    private void FilterFileRows(object sender,SelectionChangedEventArgs e)=>ApplyFileFilter();
    private void FilterFileSearch(object sender,TextChangedEventArgs e)=>ApplyFileFilter();
    private void ApplyFileFilter(){
        if(FileRows==null||FileCount==null||FileDirection==null||FileSort==null||FileSearch==null)return;
        var selected=(FileRows.SelectedItem as FileRow)?.Id;
        IEnumerable<FileRow> rows=previousRows.Where(r=>r.Name.Contains(FileSearch.Text.Trim(),StringComparison.OrdinalIgnoreCase));
        rows=FileDirection.SelectedIndex switch{1=>rows.Where(r=>r.Direction=="From iPhone"),2=>rows.Where(r=>r.Direction=="To iPhone"),3=>rows.Where(r=>r.Direction=="Local folder"),_=>rows};
        rows=FileHub.SortRows(rows,FileSort.SelectedIndex);
        var visible=rows.ToArray();FileRows.ItemsSource=visible;FileRows.SelectedItem=visible.FirstOrDefault(r=>r.Id==selected);
        FileCount.Text=$"{visible.Length} of {previousRows.Length} files · Drag files in or out";
    }
    private async void DeleteLinkedFile(object sender,RoutedEventArgs e){
        if(server==null||FileRows.SelectedItem is not FileRow row)return;
        if(row.Direction=="Local folder"){Footer.Text="This file has not been linked; delete it in File Explorer.";return;}
        if(MessageBox.Show(this,"Delete "+row.Name+" from the Windows sync folder and its linked iPhone copy? Internal recovery data is retained.","Delete linked file",MessageBoxButton.YesNo,MessageBoxImage.Warning)!=MessageBoxResult.Yes)return;
        try{await Task.Run(()=>server.Files.DeleteLinked(row.Id));Footer.Text="Deletion queued for iPhone sync.";RefreshFiles();await server.SignalBluetoothChange();}catch(Exception ex){Footer.Text=ex.Message;}
    }
    private void PreviewSelectedFile(object sender,RoutedEventArgs e){
        if(FileRows.SelectedItem is not FileRow row||row.SavedPath==null||!File.Exists(row.SavedPath)){Footer.Text="Select a saved file to preview.";return;}
        try{
            var ext=Path.GetExtension(row.SavedPath).ToLowerInvariant();
            var dlg=new Window{Title=row.Name,Owner=this,Width=660,Height=580,WindowStartupLocation=WindowStartupLocation.CenterOwner};
            var layout=new DockPanel{Margin=new Thickness(18)};var bar=new WrapPanel{Margin=new Thickness(0,0,0,10)};DockPanel.SetDock(bar,Dock.Top);layout.Children.Add(bar);
            var open=new Button{Content="Open in default app",Padding=new Thickness(12,7,12,7),Margin=new Thickness(0,0,8,0)};open.Click+=(_,_)=>{try{System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo{FileName=row.SavedPath,UseShellExecute=true});}catch(Exception ex){Footer.Text=ex.Message;}};bar.Children.Add(open);
            bar.Children.Add(new TextBlock{Text=row.SizeLabel+" · "+row.Direction,VerticalAlignment=VerticalAlignment.Center});
            if(new[]{".png",".jpg",".jpeg",".gif",".bmp",".tiff"}.Contains(ext)){
                var bitmap=new System.Windows.Media.Imaging.BitmapImage();using(var stream=File.OpenRead(row.SavedPath)){bitmap.BeginInit();bitmap.CacheOption=System.Windows.Media.Imaging.BitmapCacheOption.OnLoad;bitmap.DecodePixelWidth=1200;bitmap.StreamSource=stream;bitmap.EndInit();}bitmap.Freeze();layout.Children.Add(new Image{Source=bitmap,Stretch=System.Windows.Media.Stretch.Uniform});
            }else{layout.Children.Add(new TextBlock{Text=row.Name+"\n\nUse Open in default app for this file type.",TextWrapping=TextWrapping.Wrap,FontSize=16});}
            dlg.Content=layout;dlg.ShowDialog();
        }catch(Exception ex){Footer.Text="Preview: "+ex.Message;}
    }
    private void OpenContainingFolder(object sender,RoutedEventArgs e){
        if(FileRows.SelectedItem is not FileRow row||row.SavedPath==null||!File.Exists(row.SavedPath))return;
        try{var args=new System.Diagnostics.ProcessStartInfo{FileName="explorer.exe",UseShellExecute=false};args.ArgumentList.Add("/select,"+row.SavedPath);System.Diagnostics.Process.Start(args);}catch(Exception ex){Footer.Text=ex.Message;}
    }
    private void OpenSelectedFile(object sender,System.Windows.Input.MouseButtonEventArgs e){
        if(FileRows.SelectedItem is not FileRow row||row.SavedPath==null||!File.Exists(row.SavedPath))return;
        try{System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo{FileName=row.SavedPath,UseShellExecute=true});}
        catch(Exception ex){Footer.Text=ex.Message;}
    }
    private void FilesDragOver(object sender,System.Windows.DragEventArgs e){
        e.Effects=!outgoingFileDrag&&!e.Data.GetDataPresent(OwnDragFormat)&&e.Data.GetDataPresent(System.Windows.DataFormats.FileDrop)?System.Windows.DragDropEffects.Copy:System.Windows.DragDropEffects.None;
        DropArea.BorderBrush=e.Effects==System.Windows.DragDropEffects.Copy?System.Windows.Media.Brushes.RoyalBlue:System.Windows.Media.Brushes.Transparent;e.Handled=true;
    }
    private void FilesDragLeave(object sender,System.Windows.DragEventArgs e){DropArea.BorderBrush=System.Windows.Media.Brushes.Transparent;}
    private async void FilesDrop(object sender,System.Windows.DragEventArgs e){
        DropArea.BorderBrush=System.Windows.Media.Brushes.Transparent;e.Handled=true;
        if(outgoingFileDrag||e.Data.GetDataPresent(OwnDragFormat)){e.Effects=System.Windows.DragDropEffects.None;return;}
        if(e.Data.GetData(System.Windows.DataFormats.FileDrop) is string[] paths){
            var expanded=new List<string>(paths.Where(File.Exists));var folders=paths.Where(Directory.Exists).ToArray();
            if(folders.Length>0){
                if(MessageBox.Show(this,"Send eligible files directly inside the dropped folders? Subfolders are excluded. Only send files you are authorized to share.","Confirm folder transfer",MessageBoxButton.YesNo)!=MessageBoxResult.Yes)return;
                foreach(var folder in folders)try{
                    if((File.GetAttributes(folder)&FileAttributes.ReparsePoint)!=0)continue;
                    expanded.AddRange(Directory.EnumerateFiles(folder).Where(path=>{var i=new FileInfo(path);return i.Length>0&&(i.Attributes&(FileAttributes.ReparsePoint|FileAttributes.Hidden|FileAttributes.System))==0&&!i.Name.StartsWith("~$")&&!i.Name.StartsWith(".")&&!i.Name.EndsWith(".tmp",StringComparison.OrdinalIgnoreCase)&&!i.Name.EndsWith(".part",StringComparison.OrdinalIgnoreCase);}).Take(50));
                }catch(Exception ex){Footer.Text=ex.Message;}
            }
            await QueueFiles(expanded.Distinct(StringComparer.OrdinalIgnoreCase).Take(50).ToArray());
        }
    }
    private async Task QueueFiles(string[] paths){
        if(server==null)return;
        var hub=server.Files;int count=0;var errors=new List<string>();
        await Task.Run(()=>{foreach(var path in paths.Distinct(StringComparer.OrdinalIgnoreCase)){
            try{if(!File.Exists(path))throw new IOException("Choose files, not folders.");hub.Add(path);count++;}
            catch(Exception ex){errors.Add(Path.GetFileName(path)+": "+ex.Message);}
        }});
        Footer.Text=$"{count} file(s) queued."+(errors.Count==0?"":" "+string.Join(" · ",errors.Take(3)));RefreshFiles();
    }
    private async void SendFiles(object sender,RoutedEventArgs e) {
        if(server==null)return;var dialog=new Microsoft.Win32.OpenFileDialog{Multiselect=true,Title="Choose files to send to iPhone"};
        if(dialog.ShowDialog()!=true)return;
        await QueueFiles(dialog.FileNames);
    }
    private void UpdateReceivePath(){
        if(receiveFolder==null)return;
        ReceivePath.Text=receiveFolder.Folder is string path?(folderSyncEnabled?"Live sync folder: ":"Automatically save to: ")+path:"Choose receive folder in Settings to enable automatic saving.";
        ReceivePath.ToolTip=receiveFolder.Folder??receiveFolder.SettingsError??"No receive folder selected.";
    }
    private void OpenSettings(object sender,RoutedEventArgs e){
        if(receiveFolder==null)return;
        var settings=new Window{Title="Next Phone Link · Settings",Owner=this,Width=560,SizeToContent=SizeToContent.Height,WindowStartupLocation=WindowStartupLocation.CenterOwner,ResizeMode=ResizeMode.NoResize,Background=System.Windows.Media.Brushes.White};
        var panel=new StackPanel{Margin=new Thickness(24)};
        panel.Children.Add(new TextBlock{Text="Connections",FontSize=22,FontWeight=FontWeights.SemiBold,Margin=new Thickness(0,0,0,10)});
        var usb=new CheckBox{Content="Enable USB automatically",IsChecked=usbEnabled,Margin=new Thickness(0,0,0,10)};panel.Children.Add(usb);
        usb.Click+=async(_,_)=>{usb.IsEnabled=false;try{await SetUSB(usb.IsChecked==true);}catch(Exception ex){Footer.Text=ex.Message;usb.IsChecked=usbEnabled;}finally{usb.IsEnabled=true;}};
        var wifi=new Button{Content="Enable Wi-Fi for this session",HorizontalAlignment=HorizontalAlignment.Left,Margin=new Thickness(0,0,0,8),IsEnabled=server!=null&&!server.WiFiStatus.StartsWith("Wi-Fi listening")};panel.Children.Add(wifi);
        wifi.Click+=async(_,_)=>{if(server==null)return;if(MessageBox.Show(settings,"Enable local Wi-Fi access only on an authorized network? Windows may request firewall approval.","Enable Wi-Fi",MessageBoxButton.YesNo)!=MessageBoxResult.Yes)return;wifi.IsEnabled=false;try{await server.Start();UpdateStatus();}catch(Exception ex){Footer.Text=ex.Message;wifi.IsEnabled=true;}};
        panel.Children.Add(new TextBlock{Text="Advanced network address (used for Wi-Fi pairing)",FontSize=12,Foreground=System.Windows.Media.Brushes.DimGray});
        LoadAddresses();var addresses=new ComboBox{ItemsSource=LinkServer.Addresses(),SelectedItem=selectedAddress,Margin=new Thickness(0,5,0,16)};addresses.SelectionChanged+=(_,_)=>{selectedAddress=addresses.SelectedItem as string;};panel.Children.Add(addresses);
        panel.Children.Add(new TextBlock{Text="Received files",FontSize=22,FontWeight=FontWeights.SemiBold,Margin=new Thickness(0,0,0,10)});
        panel.Children.Add(new TextBlock{Text="Files and scanned PDFs received from your iPhone are automatically saved to the folder you choose. Existing files are never overwritten.",TextWrapping=TextWrapping.Wrap,Margin=new Thickness(0,0,0,14)});
        var path=new TextBox{Text=receiveFolder.Folder??"",IsReadOnly=true,TextWrapping=TextWrapping.Wrap,Padding=new Thickness(8),Margin=new Thickness(0,0,0,12)};
        panel.Children.Add(path);
        var choose=new Button{Content="Choose folder…",Padding=new Thickness(12,8,12,8),HorizontalAlignment=HorizontalAlignment.Left};
        panel.Children.Add(choose);
        var info=new TextBlock{Text="",TextWrapping=TextWrapping.Wrap,Margin=new Thickness(0,12,0,12)};
        panel.Children.Add(info);
        choose.Click+=(_,_)=>{
            var dialog=new Microsoft.Win32.OpenFolderDialog{Title="Choose automatic receive folder",Multiselect=false};
            if(receiveFolder.Folder is string old && Directory.Exists(old))dialog.InitialDirectory=old;
            if(dialog.ShowDialog(settings)!=true)return;
            try{receiveFolder.Set(dialog.FolderName);path.Text=receiveFolder.Folder;info.Text="Saved. Completed incoming files will be exported automatically.";UpdateReceivePath();nextAutoSave=DateTime.MinValue;TryAutoSave();}
            catch(Exception ex){info.Text=ex.Message;}
        };
        var live=new CheckBox{Content="Live two-way folder sync",IsChecked=folderSyncEnabled,Margin=new Thickness(0,8,0,10)};
        panel.Children.Add(live);
        live.Checked+=(_,_)=>{
            if(receiveFolder.Folder==null){live.IsChecked=false;info.Text="Choose a dedicated sync folder first.";return;}
            if(MessageBox.Show(settings,"All eligible files in this selected folder, including existing files, will be shared with your paired iPhone. Use only a dedicated, authorized folder. Enable live sync?","Enable folder sync",MessageBoxButton.YesNo)!=MessageBoxResult.Yes){live.IsChecked=false;return;}
            try{File.WriteAllText(folderSyncFlag!,"enabled");folderSyncEnabled=true;UpdateReceivePath();}
            catch(Exception ex){live.IsChecked=false;info.Text=ex.Message;}
        };
        live.Unchecked+=(_,_)=>{try{File.Delete(folderSyncFlag!);folderSyncEnabled=false;UpdateReceivePath();}catch(Exception ex){info.Text=ex.Message;}};
        var deletion=new CheckBox{Content="Mirror deletions from the live Windows folder to iPhone",IsChecked=deleteSyncEnabled,Margin=new Thickness(0,8,0,10)};panel.Children.Add(deletion);
        deletion.Click+=(_,_)=>{
            if(deletion.IsChecked==true&&(!folderSyncEnabled||MessageBox.Show(settings,"When a completed linked file disappears from the live folder, its matching iPhone copy will also be removed after verification. Enable?","Deletion synchronization",MessageBoxButton.YesNo)!=MessageBoxResult.Yes)){deletion.IsChecked=false;return;}
            try{if(deletion.IsChecked==true){File.WriteAllText(deleteSyncFlag!,"enabled");deleteSyncEnabled=true;}else{File.Delete(deleteSyncFlag!);deleteSyncEnabled=false;}}catch(Exception ex){info.Text=ex.Message;deletion.IsChecked=deleteSyncEnabled;}
        };
        var aiButton=new Button{Content="AI API settings…",Padding=new Thickness(12,8,12,8),HorizontalAlignment=HorizontalAlignment.Left,Margin=new Thickness(0,0,0,12)};
        aiButton.Click+=(_,_)=>ConfigureAI(settings);panel.Children.Add(aiButton);
        var done=new Button{Content="Done",Padding=new Thickness(12,8,12,8),HorizontalAlignment=HorizontalAlignment.Right,IsDefault=true};
        done.Click+=(_,_)=>settings.Close();panel.Children.Add(done);settings.MaxHeight=SystemParameters.WorkArea.Height-40;settings.Content=new ScrollViewer{Content=panel,VerticalScrollBarVisibility=ScrollBarVisibility.Auto};settings.ShowDialog();
    }
    private void ConfigureAI(Window owner){
        if(ai==null)return;
        var dialog=new Window{Title="AI API settings",Owner=owner,Width=560,SizeToContent=SizeToContent.Height,WindowStartupLocation=WindowStartupLocation.CenterOwner,ResizeMode=ResizeMode.NoResize};
        var panel=new StackPanel{Margin=new Thickness(22)};
        panel.Children.Add(new TextBlock{Text="Use a company-approved, OpenAI Responses-compatible HTTPS API. The API key is encrypted using Windows user protection. Enable automatic review only for documents you are authorized to submit to this provider.",TextWrapping=TextWrapping.Wrap,Margin=new Thickness(0,0,0,12)});
        TextBox Field(string label,string value){panel.Children.Add(new TextBlock{Text=label});var box=new TextBox{Text=value,Margin=new Thickness(0,4,0,12),Padding=new Thickness(7)};panel.Children.Add(box);return box;}
        var endpoint=Field("Full API endpoint",ai.Config.Endpoint);var model=Field("Model",ai.Config.Model);
        panel.Children.Add(new TextBlock{Text=string.IsNullOrEmpty(ai.ApiKey)?"API key (not saved)":"API key ✓ Stored securely — replace only if needed",FontWeight=FontWeights.SemiBold});var key=new PasswordBox{Margin=new Thickness(0,4,0,12),Padding=new Thickness(7)};panel.Children.Add(key);
        panel.Children.Add(new TextBlock{Text=ai.CredentialStatus+(string.IsNullOrEmpty(ai.ApiKey)?"":" · •••••••••••• (saved). Leave replacement field blank to keep it."),TextWrapping=TextWrapping.Wrap,Margin=new Thickness(0,0,0,12)});
        var auto=new CheckBox{Content="Automatically review and rename files (no per-file prompts)",IsChecked=ai.Config.AutoReview,Margin=new Thickness(0,0,0,12)};panel.Children.Add(auto);
        var message=new TextBlock{TextWrapping=TextWrapping.Wrap,Margin=new Thickness(0,0,0,10)};panel.Children.Add(message);
        var save=new Button{Content="Apply",IsDefault=true,HorizontalAlignment=HorizontalAlignment.Right};
        save.Click+=(_,_)=>{try{ai.Configure(endpoint.Text,model.Text,key.Password,auto.IsChecked==true);Footer.Text=ai.CredentialStatus;dialog.DialogResult=true;}catch(Exception ex){message.Text=ex.Message;}};
        panel.Children.Add(save);dialog.Content=panel;dialog.ShowDialog();
    }
    private async void ReviewFile(object sender,RoutedEventArgs e){
        if(reviewing||autoAiRunning||server==null||ai==null||FileRows.SelectedItem is not FileRow row)return;
        try{
            if(row.Id.StartsWith("local:")){Footer.Text="Enable live folder sync and allow the file to be queued first.";return;}
            var source=server.Files.ReviewSource(row.Id);
            if(string.IsNullOrEmpty(ai.ApiKey)){ConfigureAI(this);if(string.IsNullOrEmpty(ai.ApiKey))return;}
            if(MessageBox.Show(this,"Send the selected document or extracted text to the configured AI provider?\n"+ai.Config.Endpoint+"\nOnly proceed if authorized to share this file.","Confirm AI review",MessageBoxButton.YesNo,MessageBoxImage.Question)!=MessageBoxResult.Yes)return;
            reviewing=true;Footer.Text="Reviewing "+source.Name+"…";
            var suggested=await ai.Suggest(source.Path,source.Name,CancellationToken.None);
            ShowRename(row.Id,source.Name,suggested);
        }catch(Exception ex){Footer.Text=ex.Message;}finally{reviewing=false;}
    }
    private void RenameFile(object sender,RoutedEventArgs e){
        if(server==null||FileRows.SelectedItem is not FileRow row)return;
        try{var source=server.Files.ReviewSource(row.Id);ShowRename(row.Id,source.Name,source.Name);}catch(Exception ex){Footer.Text=ex.Message;}
    }
    private void ShowRename(string id,string original,string proposed){
        if(server==null)return;
        var dialog=new Window{Owner=this,Title="Approve filename",Width=570,SizeToContent=SizeToContent.Height,WindowStartupLocation=WindowStartupLocation.CenterOwner,ResizeMode=ResizeMode.NoResize};
        var panel=new StackPanel{Margin=new Thickness(22)};
        panel.Children.Add(new TextBlock{Text="Current: "+original,TextWrapping=TextWrapping.Wrap,Margin=new Thickness(0,0,0,12)});
        panel.Children.Add(new TextBlock{Text="Proposed filename (editable)"});
        var name=new TextBox{Text=proposed,Padding=new Thickness(8),Margin=new Thickness(0,6,0,12)};panel.Children.Add(name);
        var info=new TextBlock{Text="Approve to rename the saved file and sync the name to the iPhone.",TextWrapping=TextWrapping.Wrap,Margin=new Thickness(0,0,0,12)};panel.Children.Add(info);
        var approve=new Button{Content="Rename and sync",IsDefault=true,HorizontalAlignment=HorizontalAlignment.Right};
        approve.Click+=(_,_)=>{try{var actual=server.Files.RenameReceived(id,name.Text);Footer.Text="Renamed to "+actual+" · iPhone sync on next connection.";RefreshFiles();dialog.DialogResult=true;}catch(Exception ex){info.Text=ex.Message;}};
        panel.Children.Add(approve);dialog.Content=panel;dialog.ShowDialog();
    }
    private void OpenScanner(object sender,RoutedEventArgs e)=>ShowScanner(sender,e,false);
    private void QuickScan(object sender,RoutedEventArgs e)=>ShowScanner(sender,e,true);
    private void ShowScanner(object sender,RoutedEventArgs e,bool quick){
        if(receiveFolder?.Folder is not string path||!Directory.Exists(path)){
            Footer.Text="Choose an existing receive/sync folder in Settings before scanning.";
            OpenSettings(sender,e);
            if(receiveFolder?.Folder is not string selected||!Directory.Exists(selected))return;
            path=selected;
        }
        if(!quick&&folderSyncEnabled&&MessageBox.Show(this,"Scans will be saved to your live sync folder and eligible files will also sync to the paired iPhone. Continue?","Scan to sync folder",MessageBoxButton.YesNo,MessageBoxImage.Information)!=MessageBoxResult.Yes)return;
        var prefs=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"NextPhoneLink","scanner-settings.json");
        var scanner=new ScannerWindow(path,prefs,files=>{Footer.Text=$"Scanned · {Path.GetFileName(files[0])} · {files.Sum(p=>new FileInfo(p).Length)/1048576d:0.00} MB";nextFolderScan=DateTime.MinValue;RefreshFiles();},quick){Owner=this};
        scanner.ShowDialog();
    }
    private void OpenReceiveFolder(object sender,RoutedEventArgs e){
        if(receiveFolder?.Folder is not string path){OpenSettings(sender,e);return;}
        try{if(!Directory.Exists(path))throw new DirectoryNotFoundException("Receive folder unavailable. Update Settings.");System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo{FileName=path,UseShellExecute=true});}
        catch(Exception ex){Footer.Text=ex.Message;}
    }
    private async void TryFolderSync(){
        if(closing||server==null||!folderSyncEnabled||folderScanRunning||receiveFolder?.Folder is not string path||DateTime.UtcNow<nextFolderScan)return;
        folderScanRunning=true;nextFolderScan=DateTime.UtcNow.AddSeconds(3);
        try{var hub=server.Files;await Task.Run(()=>hub.ScanFolder(path,deleteSyncEnabled));}
        catch(Exception ex){Footer.Text="Folder sync: "+ex.Message;}
        finally{folderScanRunning=false;}
    }
    private async void TryAutoAI(){
        if(closing||server==null||ai==null||reviewing||autoAiRunning||!ai.Config.AutoReview||string.IsNullOrWhiteSpace(ai.ApiKey)||DateTime.UtcNow<nextAiCheck)return;
        autoAiRunning=true;nextAiCheck=DateTime.UtcNow.AddSeconds(3);
        try{
            var hub=server.Files;var pending=await Task.Run(()=>hub.PendingAi());
            foreach(var entry in pending){
                if(closing||!ai.Config.AutoReview)break;
                if(aiRetry.TryGetValue(entry.Id,out var retry)&&DateTime.UtcNow<retry)continue;
                if(!AiReview.Supports(entry.Name,new FileInfo(entry.Path).Length)){hub.MarkAiReviewed(entry.Id);continue;}
                try{
                    var suggestion=await ai.Suggest(entry.Path,entry.Name,automationStop.Token);
                    if(!closing&&ai.Config.AutoReview)await Task.Run(()=>hub.RenameReceived(entry.Id,suggestion));
                    aiRetry.Remove(entry.Id);
                }catch(OperationCanceledException){break;}
                catch(Exception ex){aiRetry[entry.Id]=DateTime.UtcNow.AddMinutes(10);Footer.Text="AI review deferred: "+ex.Message;}
                break;
            }
        }catch(Exception ex){Footer.Text="Automatic AI review: "+ex.Message;}
        finally{autoAiRunning=false;}
    }
    private async void TryAutoSave(){
        if(closing||server==null||receiveFolder?.Folder is not string path||autoSaveRunning||DateTime.UtcNow<nextAutoSave)return;
        autoSaveRunning=true;nextAutoSave=DateTime.UtcNow.AddSeconds(2);
        try{
            var hub=server.Files;var result=await Task.Run(()=>hub.AutoSaveCompleted(path,folderSyncEnabled));
            if(result.Error!=null){Footer.Text="Automatic save failed: "+result.Error;nextAutoSave=DateTime.UtcNow.AddSeconds(10);}
            else if(result.Saved>0)Footer.Text=$"{result.Saved} received file(s) saved automatically.";
            RefreshFiles();
        }catch(Exception ex){Footer.Text="Automatic save failed: "+ex.Message;nextAutoSave=DateTime.UtcNow.AddSeconds(10);}
        finally{autoSaveRunning=false;}
    }
    private void SetMirrorStatus(string message){phonePreview?.SetStatus(message);}
    private void StartMirrorRendering(){if(mirrorRendering)return;presentedSince=System.Diagnostics.Stopwatch.GetTimestamp();presentedFrames=0;presentedFps=0;mirrorRendering=true;System.Windows.Media.CompositionTarget.Rendering+=OnMirrorRendering;}
    private void StopMirrorRendering(){if(!mirrorRendering)return;System.Windows.Media.CompositionTarget.Rendering-=OnMirrorRendering;mirrorRendering=false;}
    private void OnMirrorRendering(object? sender,EventArgs e)=>RenderMirrorFrame();
    private void RenderMirrorFrame()
    {
        var frame=Interlocked.Exchange(ref pendingFrame,null);
        if(frame!=null&&mirrorCancel?.IsCancellationRequested==false){
            shownFrame=frame;phonePreview?.ShowFrame(frame.Bitmap);if(phonePreview?.WindowState!=WindowState.Minimized)presentedFrames++;
        }
        long now=System.Diagnostics.Stopwatch.GetTimestamp();
        double interval=System.Diagnostics.Stopwatch.GetElapsedTime(presentedSince,now).TotalSeconds;
        if(interval>=1){presentedFps=presentedFrames/interval;presentedFrames=0;presentedSince=now;}
        if(shownFrame!=null&&System.Diagnostics.Stopwatch.GetElapsedTime(lastMirrorStatus,now).TotalMilliseconds>=500){
            lastMirrorStatus=now;var f=shownFrame;
            var age=System.Diagnostics.Stopwatch.GetElapsedTime(f.Timestamp,now).TotalSeconds;
            string status=age>2?$"Waiting for new frame · {age:0.0}s ago":$"{(liveMirror?"Live USB":"Screenshot USB · slow fallback")} · {presentedFps:0.0} display fps · {f.Fps:0.0} decoded fps · {f.Bitmap.PixelWidth} × {f.Bitmap.PixelHeight} · capture {f.CaptureMs:0} ms · decode {f.DecodeMs:0} ms";
            if(!liveMirror&&waitingForLive)status+=" · Start Next Phone Link USB broadcast on iPhone; live detection automatic";
            if(DateTime.UtcNow<clipboardNoticeUntil&&clipboardNotice!=null)status=clipboardNotice+" · "+status;
            SetMirrorStatus(status);
        }
    }
    private async void StartMirror(object sender,RoutedEventArgs e)
    {
        if(closing)return;
        if(phonePreview!=null){if(phonePreview.WindowState==WindowState.Minimized)phonePreview.WindowState=WindowState.Normal;phonePreview.Activate();return;}
        if(mirrorTask!=null&&!mirrorTask.IsCompleted){Footer.Text="Previous preview is stopping.";return;}
        // One click: use an already authorized live stream, or the trusted USB screenshot service.
        liveMirror=false;waitingForLive=true;Interlocked.Exchange(ref mirrorProbeRequested,0);
        var preview=new PhonePreviewWindow(CopyMirror,()=>{Interlocked.Exchange(ref mirrorProbeRequested,1);SetMirrorStatus("Checking for authorized live broadcast…");});
        preview.Closed+=(_,_)=>{
            if(ReferenceEquals(phonePreview,preview)){phonePreview=null;mirrorCancel?.Cancel();shownFrame=null;Interlocked.Exchange(ref pendingFrame,null);}
        };
        phonePreview=preview;
        shownFrame=null;Interlocked.Exchange(ref pendingFrame,null);
        mirrorCancel=new CancellationTokenSource();var ct=mirrorCancel.Token;
        preview.SetStatus("Checking for live USB broadcast on your paired iPhone…");
        preview.Show();
        StartMirrorRendering();mirrorTask=Task.Run(()=>RunMirror(ct),ct);
        try{await mirrorTask;}
        catch(OperationCanceledException){SetMirrorStatus("Preview stopped.");}
        finally{
            StopMirrorRendering();Interlocked.Exchange(ref pendingFrame,null);shownFrame=null;
            preview.ShowFrame(null);
            mirrorCancel.Dispose();mirrorCancel=null;
            if(ReferenceEquals(phonePreview,preview))preview.SetStopped();
        }
    }
    private async Task<LiveUsbCapture?> ProbeLiveMirror(string selectedId,CancellationToken ct)
    {
        if(server==null||!string.Equals(server.PairedUsbId,selectedId,StringComparison.OrdinalIgnoreCase))return null;
        var secret=server.MirrorSecret();
        try{
            using var probe=CancellationTokenSource.CreateLinkedTokenSource(ct);
            probe.CancelAfter(TimeSpan.FromSeconds(5));
            try{return await LiveUsbCapture.Connect(selectedId,secret,probe.Token).ConfigureAwait(false);}
            catch(System.Security.Cryptography.CryptographicException){throw;}
            catch(Exception)when(!ct.IsCancellationRequested){return null;}
        }finally{System.Security.Cryptography.CryptographicOperations.ZeroMemory(secret);}
    }
    private async Task RunMirror(CancellationToken ct)
    {
        string? selectedId=server?.PairedUsbId;
        string result="Preview stopped.";
        int failures=0;
        try{
            while(!ct.IsCancellationRequested){
                try{
                    var ids=await UsbLink.AttachedDeviceIds(ct).ConfigureAwait(false);
                    if(string.IsNullOrWhiteSpace(selectedId)){
                        if(ids.Length!=1){
                            await Dispatcher.InvokeAsync(()=>SetMirrorStatus(ids.Length==0?"Connect and trust your iPhone by USB…":"Connect only the iPhone you want to view."));
                            await Task.Delay(2000,ct).ConfigureAwait(false);
                            continue;
                        }
                        selectedId=ids[0];
                    }
                    // Pin the session to the original device; never switch to a different attached phone.
                    if(!ids.Contains(selectedId,StringComparer.OrdinalIgnoreCase)){
                        await Dispatcher.InvokeAsync(()=>SetMirrorStatus("Waiting for the selected iPhone to reconnect…"));
                        await Task.Delay(2000,ct).ConfigureAwait(false);
                        continue;
                    }
                    // First prefer an existing owner-authorized broadcast. If unavailable,
                    // use the trusted USB screenshot fallback and periodically retry live.
                    LiveUsbCapture? liveCapture=await ProbeLiveMirror(selectedId,ct).ConfigureAwait(false);
                    if(liveCapture==null){
                        liveMirror=false;waitingForLive=true;
                        await Dispatcher.InvokeAsync(()=>SetMirrorStatus("Waiting for live broadcast · screenshot fallback. Start Next Phone Link USB on iPhone; no need to reopen this window."));
                        using var capture=new GoIosCapture(selectedId);
                        await capture.Prepare(ct).ConfigureAwait(false);
                        double fps=0;
                        long last=System.Diagnostics.Stopwatch.GetTimestamp();
                        var nextProbe=DateTime.UtcNow; // also check immediately after preparing fallback
                        while(!ct.IsCancellationRequested){
                            if(DateTime.UtcNow>=nextProbe||Interlocked.Exchange(ref mirrorProbeRequested,0)==1){
                                nextProbe=DateTime.UtcNow.AddSeconds(3);
                                liveCapture=await ProbeLiveMirror(selectedId,ct).ConfigureAwait(false);
                                if(liveCapture!=null)break;
                                // Delay is measured after an unsuccessful probe so slow hardware cannot starve screenshots.
                                nextProbe=DateTime.UtcNow.AddSeconds(3);
                            }
                            long started=System.Diagnostics.Stopwatch.GetTimestamp();
                            var bytes=await capture.Capture(ct).ConfigureAwait(false);
                            ct.ThrowIfCancellationRequested();
                            long captured=System.Diagnostics.Stopwatch.GetTimestamp();
                            PublishDecoded(bytes,started,captured,ref last,ref fps,ct);
                            failures=0;
                            int remaining=40-(int)System.Diagnostics.Stopwatch.GetElapsedTime(started).TotalMilliseconds;
                            if(remaining>0)await Task.Delay(remaining,ct).ConfigureAwait(false);
                        }
                    }
                    using var liveSession=liveCapture;
                    ct.ThrowIfCancellationRequested();
                    if(liveSession!=null){
                        // Discard the old screenshot and reset counters before the first live frame.
                        Interlocked.Exchange(ref pendingFrame,null);
                        await Dispatcher.InvokeAsync(()=>{
                            shownFrame=null;phonePreview?.ShowFrame(null);presentedFrames=0;presentedFps=0;
                            presentedSince=System.Diagnostics.Stopwatch.GetTimestamp();lastMirrorStatus=0;
                            liveMirror=true;waitingForLive=false;
                            SetMirrorStatus("Live USB authenticated · switching to video stream…");
                        });
                        await RunLiveFrames(liveSession,ct).ConfigureAwait(false);
                        ct.ThrowIfCancellationRequested();
                        throw new IOException("Live stream ended; waiting for a new authorized broadcast.");
                    }
                }catch(OperationCanceledException)when(ct.IsCancellationRequested){break;}
                catch(System.Security.Cryptography.CryptographicException ex){
                    // Do not silently bypass an explicitly failed live-stream authentication.
                    result=ex.Message+" Close the preview and verify device pairing.";
                    break;
                }
                catch(Exception ex)when(!ct.IsCancellationRequested){
                    liveMirror=false;waitingForLive=true;
                    Interlocked.Exchange(ref pendingFrame,null);
                    await Dispatcher.InvokeAsync(()=>{
                        shownFrame=null;
                        phonePreview?.ShowFrame(null);
                        SetMirrorStatus("USB reconnecting · "+ex.Message);
                    });
                    failures=Math.Min(failures+1,4);
                    await Task.Delay(TimeSpan.FromSeconds(Math.Min(8,failures*2)),ct).ConfigureAwait(false);
                }
            }
        }catch(OperationCanceledException)when(ct.IsCancellationRequested){}
        finally{await Dispatcher.InvokeAsync(()=>SetMirrorStatus(result));}
    }
    private sealed record EncodedMirrorFrame(byte[] Bytes,long Started,long Received);
    private async Task RunLiveFrames(LiveUsbCapture capture,CancellationToken ct)
    {
        using var stop=CancellationTokenSource.CreateLinkedTokenSource(ct);
        var token=stop.Token;
        var queue=System.Threading.Channels.Channel.CreateBounded<EncodedMirrorFrame>(
            new System.Threading.Channels.BoundedChannelOptions(1){SingleReader=true,SingleWriter=true,FullMode=System.Threading.Channels.BoundedChannelFullMode.DropOldest});
        // USB reads/authentication continue while the independent JPEG decoder
        // works. Only the newest complete authenticated image is retained.
        var receiver=Task.Run(async ()=>{
            try{
                while(!token.IsCancellationRequested){
                    long start=System.Diagnostics.Stopwatch.GetTimestamp();
                    byte[] bytes=await capture.Capture(token).ConfigureAwait(false);
                    queue.Writer.TryWrite(new EncodedMirrorFrame(bytes,start,System.Diagnostics.Stopwatch.GetTimestamp()));
                }
                queue.Writer.TryComplete();
            }catch(OperationCanceledException)when(token.IsCancellationRequested){queue.Writer.TryComplete();}
            catch(Exception ex){queue.Writer.TryComplete(ex);}
        },CancellationToken.None);
        try{
            long last=System.Diagnostics.Stopwatch.GetTimestamp();double fps=0;
            await foreach(var frame in queue.Reader.ReadAllAsync(token).ConfigureAwait(false)){
                PublishDecoded(frame.Bytes,frame.Started,frame.Received,ref last,ref fps,token);
            }
        }finally{stop.Cancel();await receiver.ConfigureAwait(false);}
    }
    private void PublishDecoded(byte[] bytes,long started,long captured,ref long last,ref double fps,CancellationToken ct)
    {
        var decodeStarted=System.Diagnostics.Stopwatch.GetTimestamp();
        var bitmap=new System.Windows.Media.Imaging.BitmapImage();
        using(var stream=new MemoryStream(bytes)){bitmap.BeginInit();bitmap.CacheOption=System.Windows.Media.Imaging.BitmapCacheOption.OnLoad;bitmap.StreamSource=stream;bitmap.EndInit();}
        bitmap.Freeze();
        var decoded=System.Diagnostics.Stopwatch.GetTimestamp();
        var elapsed=System.Diagnostics.Stopwatch.GetElapsedTime(last,decoded).TotalSeconds;
        var instant=1/Math.Max(elapsed,0.001);fps=fps==0?instant:fps*0.75+instant*0.25;last=decoded;
        ct.ThrowIfCancellationRequested();
        Interlocked.Exchange(ref pendingFrame,new MirrorFrame(bitmap,System.Diagnostics.Stopwatch.GetElapsedTime(started,captured).TotalMilliseconds,System.Diagnostics.Stopwatch.GetElapsedTime(decodeStarted,decoded).TotalMilliseconds,fps,decoded));
    }
    private void CopyMirror()
    {
        if(shownFrame is MirrorFrame frame&&mirrorCancel?.IsCancellationRequested==false)try{
            Clipboard.SetImage(frame.Bitmap);clipboardNotice=liveMirror?"Live frame copied":"Full-resolution screenshot copied";clipboardNoticeUntil=DateTime.UtcNow.AddSeconds(3);SetMirrorStatus("Screenshot copied. Paste with Ctrl+V.");
        }catch(Exception ex){SetMirrorStatus("Clipboard: "+ex.Message);}
    }
    
    private void RefreshItems() {
        if (store == null) return;
        refreshing = true;
        var items = store.Snapshot().Where(x => !x.Deleted).OrderByDescending(x => x.Revision).ThenBy(x => x.Id).ToArray();
        Items.ItemsSource = items; Items.SelectedItem = items.FirstOrDefault(x => x.Id == editing);
        ItemCount.Text = $"Shared items · {items.Length}"; refreshing = false;
        if (editing != null && Items.SelectedItem == null) { ResetEditor(); Footer.Text = "Selected item was deleted on the other device."; }
    }
    private void SelectItem(object sender, SelectionChangedEventArgs e) {
        if (refreshing || Items.SelectedItem is not LinkItem item) return;
        editing = item.Id; Draft.Text = item.Text; EditorTitle.Text = "Edit shared item"; SaveButton.Content = "Save changes"; DeleteButton.IsEnabled = true;
    }
    private void ResetEditor() { editing = null; Items.SelectedItem = null; Draft.Text = ""; EditorTitle.Text = "New shared item"; SaveButton.Content = "Add item"; DeleteButton.IsEnabled = false; }
    private void NewItem(object sender, RoutedEventArgs e) => ResetEditor();
    private void DraftChanged(object sender, TextChangedEventArgs e) { if (Count != null && Draft != null) Count.Text = $"{Encoding.UTF8.GetByteCount(Draft.Text)} / 4096 bytes"; }
    private void SaveItem(object sender, RoutedEventArgs e) { if (store == null || server == null) return; try { store.Save(server.Device, editing, Draft.Text, false); ResetEditor(); Footer.Text = "Saved locally · automatically synchronized when connected."; } catch (Exception ex) { Footer.Text = ex.Message; } }
    private void DeleteItem(object sender, RoutedEventArgs e) { if (store == null || server == null || editing == null) return; try { store.Save(server.Device, editing, "", true); ResetEditor(); Footer.Text = "Deleted · change will synchronize automatically."; } catch (Exception ex) { Footer.Text = ex.Message; } }
    private async void OnClosing(object? sender, CancelEventArgs e) { if (closing) return; e.Cancel = true; closing = true; automationStop.Cancel(); noticeBanner?.Close();noticeBanner=null; mirrorCancel?.Cancel(); StopMirrorRendering(); phonePreview?.Close();notificationDevice=null;ancs.Dispose();timer.Stop(); if(tray!=null){tray.Visible=false;tray.Dispose();tray=null;} trayBrand?.Dispose(); try { if(mirrorTask!=null)await mirrorTask; if (server != null) await server.Stop(); } catch { } finally { Close(); } }
}
