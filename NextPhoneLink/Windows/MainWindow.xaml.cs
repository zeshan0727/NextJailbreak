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
    private string? inventoryUdid;
    private PhoneMirrorWindow? mirror;
    private readonly Dictionary<string,System.Windows.Media.ImageSource?> appIcons=new(StringComparer.Ordinal);
    private System.Windows.Media.ImageSource? AppIcon(PhoneApp app){
        if(appIcons.TryGetValue(app.AppId,out var cached))return cached;
        System.Windows.Media.ImageSource? image=null;
        if(!string.IsNullOrWhiteSpace(app.IconBase64))try{
            var bytes=Convert.FromBase64String(app.IconBase64);
            if(bytes.Length<=524288){
                var bitmap=new System.Windows.Media.Imaging.BitmapImage();
                using var stream=new MemoryStream(bytes);
                bitmap.BeginInit();bitmap.CacheOption=System.Windows.Media.Imaging.BitmapCacheOption.OnLoad;bitmap.DecodePixelWidth=80;bitmap.StreamSource=stream;bitmap.EndInit();bitmap.Freeze();image=bitmap;
            }
        }catch{}
        appIcons[app.AppId]=image;return image;
    }
    private void FilterApps(object sender,RoutedEventArgs e)=>UpdateNotificationViews();
    private void OpenAppDoubleClick(object sender,System.Windows.Input.MouseButtonEventArgs e)=>StartSelectedApp();
    private void OpenAppControl(object sender,RoutedEventArgs e)=>StartSelectedApp();
    private void StartSelectedApp(){if(AppRows.SelectedItem is AppView app)StartPhoneControl(app.AppId,app.Name);}
    private readonly Dictionary<string,string> recentControlCodes=new(StringComparer.OrdinalIgnoreCase);
    private void StartPhoneControl(string bundle,string name){
        if(inventoryUdid==null){InventoryStatus.Text="Load USB apps first to select your trusted iPhone.";return;}
        if(mirror!=null){mirror.Activate();return;}
        if(MessageBox.Show(this,"Open "+name+" on your own unlocked iPhone? Install the Next Phone Control RootHide DEB first, then tap Phone Control on the iPhone to activate your saved five-digit code. This grants temporary screen viewing and experimental input over the selected USB connection. Screen images travel locally over USB and an in-memory pipe; no screenshot files are written. Locking the phone or tapping STOP ends control.","Start local iPhone control",MessageBoxButton.YesNo,MessageBoxImage.Question)!=MessageBoxResult.Yes)return;
        var dialog=new Window{Title="On-device control code",Owner=this,WindowStartupLocation=WindowStartupLocation.CenterOwner,SizeToContent=SizeToContent.WidthAndHeight,ResizeMode=ResizeMode.NoResize};
        var stack=new StackPanel{Margin=new Thickness(18),Width=320};
        stack.Children.Add(new TextBlock{Text="Tap Phone Control on the unlocked iPhone. Enter its saved 5-digit code. Long-press the idle Phone Control button to reset the code.",TextWrapping=TextWrapping.Wrap,Margin=new Thickness(0,0,0,10)});
        var box=new PasswordBox{MaxLength=5,Margin=new Thickness(0,0,0,10)};if(recentControlCodes.TryGetValue(inventoryUdid,out var previousCode))box.Password=previousCode;stack.Children.Add(box);
        var start=new Button{Content="Connect via USB",IsDefault=true,Padding=new Thickness(8)};stack.Children.Add(start);
        string code="";start.Click+=(_,_)=>{var input=box.Password.Trim().ToUpperInvariant();if(input.Length!=5||input.Any(c=>c<'0'||c>'9')){MessageBox.Show(dialog,"Enter the five digits shown on your iPhone.");return;}code=input;dialog.DialogResult=true;};
        dialog.Content=stack;dialog.Loaded+=(_,_)=>box.Focus();
        if(dialog.ShowDialog()!=true)return;
        recentControlCodes[inventoryUdid]=code;
        var window=new PhoneMirrorWindow(inventoryUdid,bundle,name,code){Owner=this,WindowStartupLocation=WindowStartupLocation.CenterOwner};
        mirror=window;window.Closed+=(_,_)=>mirror=null;window.Show();
    }
    private bool reviewing,usbEnabled,folderSyncEnabled,folderScanRunning,autoAiRunning;
    private string? folderSyncFlag;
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
            server = new LinkServer(folder, store);
            receiveFolder=new ReceiveFolder(Path.Combine(folder,"receive-folder.json"));
            ai=new AiReview(Path.Combine(folder,"ai-settings.json"));
            if(!string.IsNullOrEmpty(ai.ApiKey)||File.Exists(Path.Combine(folder,"ai-settings.json")))Footer.Text=ai.CredentialStatus;
            folderSyncFlag=Path.Combine(folder,"folder-sync.enabled");folderSyncEnabled=File.Exists(folderSyncFlag);
            UpdateReceivePath();
            store.Changed += () => Dispatcher.BeginInvoke(new Action(RefreshItems));
            RefreshItems(); LoadAddresses(); await server.StartBluetooth();
            tray=new System.Windows.Forms.NotifyIcon{Icon=System.Drawing.SystemIcons.Information,Text="Next Phone Link",Visible=true};
            tray.DoubleClick+=(_,_)=>Dispatcher.BeginInvoke(new Action(()=>{WindowState=WindowState.Normal;Activate();}));
            ancs.Changed+=()=>Dispatcher.BeginInvoke(new Action(UpdateNotificationViews));
            ancs.Received+=notice=>Dispatcher.BeginInvoke(new Action(()=>ShowPhoneNotice(notice)));
            ready = true; CopyPair.IsEnabled = true; Status.Text = "Ready · waiting for iPhone";
            timer.Tick += (_, _) => { UpdateStatus(); RefreshFiles(); TryAutoSave(); TryFolderSync(); TryAutoAI(); TryReconnectNotifications(); }; RefreshFiles(); TryAutoSave(); timer.Start();
        } catch (Exception ex) { Status.Text = "Unable to start"; Footer.Text = ex.Message; }
    }
    private void UpdateStatus() {
        if (!ready || server == null) return;
        var contact = server.LastContact;
        Status.Text = contact is null ? "Ready · waiting for iPhone" : (DateTime.UtcNow - contact.Value).TotalSeconds < 6 ? "Connected · " + server.Transport : "Idle · waiting for iPhone sync";
        ConnectionDot.Fill=new System.Windows.Media.SolidColorBrush(Status.Text.StartsWith("Connected")?System.Windows.Media.Color.FromRgb(22,134,90):System.Windows.Media.Color.FromRgb(211,155,64));
        AutomationStatus.Text=(ai?.Config.AutoReview==true?"Automatic AI review enabled":"Automatic AI review off")+"  ·  "+(string.IsNullOrEmpty(ai?.ApiKey)?"API not configured":"API key saved")+(folderSyncEnabled?"  ·  Live folder sync enabled":"");
        LastSync.Text = (contact is null ? "No sync yet" : "Last sync " + contact.Value.ToLocalTime().ToString("T")) + " · " + server.BluetoothStatus + "\n" + server.WiFiStatus + " · " + server.UsbStatus;
    }
    private void LoadAddresses() { var old = Addresses.SelectedItem as string; var ips = LinkServer.Addresses(); Addresses.ItemsSource = ips; Addresses.SelectedItem = ips.Contains(old) ? old : ips.FirstOrDefault(); }
    private async void ToggleUSB(object sender,RoutedEventArgs e){
        if(server==null)return;
        UsbButton.IsEnabled=false;
        try{
            if(usbEnabled){await server.StopUsb();usbEnabled=false;UsbButton.Content="Enable USB";}
            else {
                if(MessageBox.Show(this,"Use only an authorized USB data connection. Apple Devices or iTunes driver must already be installed. Continue?","USB connection",MessageBoxButton.YesNo)!=MessageBoxResult.Yes)return;
                server.StartUsb();usbEnabled=true;UsbButton.Content="Disable USB";Footer.Text="Connect the trusted iPhone and select USB in Next Phone Link.";
            }
        }catch(Exception ex){Footer.Text=ex.Message;}
        finally{UsbButton.IsEnabled=true;}
    }
    private async void EnableWiFi(object sender, RoutedEventArgs e) {
        if(server==null || WifiButton.IsEnabled==false)return;
        WifiButton.IsEnabled=false;
        try { await server.Start(); Footer.Text="Wi-Fi enabled. Only use on a network where this is authorized."; }
        catch(Exception ex) { Footer.Text=ex.Message; }
    }
    private void RefreshAddresses(object sender, RoutedEventArgs e) => LoadAddresses();
    private void ShowPairQr(object sender,RoutedEventArgs e){
        if(server==null)return;
        var code=server.PairingCode(Addresses.SelectedItem as string??"127.0.0.1");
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
            notificationDevice=chosen.Id;usbApps=Array.Empty<PhoneApp>();mutedApps.Clear();nextNotificationReconnect=DateTime.UtcNow.AddSeconds(20);
            await ancs.Connect(notificationDevice);
        }catch(Exception ex){AncsStatus.Text=ex.Message;}
        finally{notificationConnecting=false;}
    }
    private async void TryReconnectNotifications(){
        if(closing||notificationConnecting||notificationDevice==null||ancs.Connected||DateTime.UtcNow<nextNotificationReconnect)return;
        nextNotificationReconnect=DateTime.UtcNow.AddSeconds(30);notificationConnecting=true;
        try{await ancs.Connect(notificationDevice);}finally{notificationConnecting=false;}
    }
    private void DisconnectNotifications(object sender,RoutedEventArgs e){notificationDevice=null;ancs.Disconnect();usbApps=Array.Empty<PhoneApp>();mutedApps.Clear();UpdateNotificationViews();}
    private void ClearNotifications(object sender,RoutedEventArgs e)=>ancs.Clear();
    private void ShowPhoneNotice(PhoneNotice notice){
        if(closing||notificationDevice==null||mutedApps.Contains(notice.AppId)||NoticeBanners.IsChecked!=true)return;
        // Do not display private message text in a desktop banner.
        tray?.ShowBalloonTip(4000,"iPhone · "+notice.App,"New notification. Open Next Phone Link to view.",System.Windows.Forms.ToolTipIcon.Info);
    }
    private void FilterNotifications(object sender,TextChangedEventArgs e)=>UpdateNotificationViews();
    private void UpdateNotificationViews(){
        if(closing||NoticeRows==null||AppRows==null||AncsStatus==null||NoticeSearch==null||AppSearch==null)return;
        AncsStatus.Text=ancs.Status+" · independent of USB / Wi-Fi file transfers";
        string query=NoticeSearch.Text.Trim();
        bool Match(string x,string q)=>x.Contains(q,StringComparison.OrdinalIgnoreCase);
        NoticeRows.ItemsSource=ancs.Snapshot().Where(n=>!mutedApps.Contains(n.AppId)&&(Match(n.App,query)||Match(n.Title,query)||Match(n.Message,query))).ToArray();
        var selected=(AppRows.SelectedItem as AppView)?.AppId;
        var apps=usbApps.Concat(ancs.Apps()).DistinctBy(a=>a.AppId)
            .Where(a=>ShowSystemApps?.IsChecked==true||a.Source!="USB inventory"||a.ApplicationType=="User"||!string.IsNullOrWhiteSpace(a.IconBase64))
            .OrderBy(a=>a.Name).Where(a=>Match(a.Name,AppSearch.Text)||Match(a.AppId,AppSearch.Text))
            .Select(a=>new AppView(a.AppId,a.Name,a.Version,a.Source,mutedApps.Contains(a.AppId)?"Muted":"Enabled",AppIcon(a))).ToArray();
        AppRows.ItemsSource=apps;AppRows.SelectedItem=apps.FirstOrDefault(a=>a.AppId==selected);
    }
    private void ToggleAppMute(object sender,RoutedEventArgs e){if(AppRows.SelectedItem is AppView app){if(!mutedApps.Add(app.AppId))mutedApps.Remove(app.AppId);UpdateNotificationViews();}}
    private void OpenNotification(object sender,System.Windows.Input.MouseButtonEventArgs e)=>OpenSelectedNotice();
    private void OpenNotificationButton(object sender,RoutedEventArgs e)=>OpenSelectedNotice();
    private void OpenSelectedNotice(){
        if(NoticeRows.SelectedItem is not PhoneNotice notice)return;
        var dialog=new Window{Title=notice.App+" · Notification",Owner=this,Width=580,MinHeight=440,SizeToContent=SizeToContent.Height,WindowStartupLocation=WindowStartupLocation.CenterOwner,Background=System.Windows.Media.Brushes.White};
        var panel=new StackPanel{Margin=new Thickness(20)};
        panel.Children.Add(new TextBlock{Text=notice.App+" · "+notice.Received.ToString("g"),Foreground=System.Windows.Media.Brushes.SteelBlue,Margin=new Thickness(0,0,0,8)});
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
        var openApp=new Button{Content="Open app on iPhone / control",Margin=new Thickness(0,12,0,0)};openApp.Click+=(_,_)=>{dialog.Close();StartPhoneControl(notice.AppId,notice.App);};panel.Children.Add(openApp);
        var close=new Button{Content="Close",IsCancel=true,HorizontalAlignment=HorizontalAlignment.Right,Margin=new Thickness(0,12,0,0)};panel.Children.Add(close);
        dialog.Content=new ScrollViewer{Content=panel,VerticalScrollBarVisibility=ScrollBarVisibility.Auto};dialog.MaxHeight=SystemParameters.WorkArea.Height-40;dialog.ShowDialog();
    }
    private async void LoadUsbApps(object sender,RoutedEventArgs e){
        if(inventoryLoading)return;inventoryLoading=true;
        try{
            var ids=await UsbLink.AttachedDeviceIds(automationStop.Token);
            if(ids.Length==0){InventoryStatus.Text="Connect and trust an iPhone by USB. Apple Mobile Device Service is required.";return;}
            string? udid=ids.Length==1?ids[0]:null;
            if(udid==null){
                var dialog=new Window{Title="Select USB iPhone",Owner=this,Width=440,SizeToContent=SizeToContent.Height,WindowStartupLocation=WindowStartupLocation.CenterOwner};
                var panel=new StackPanel{Margin=new Thickness(20)};panel.Children.Add(new TextBlock{Text="Choose the iPhone you want to inventory.",Margin=new Thickness(0,0,0,10)});
                var devices=new ComboBox{ItemsSource=ids,SelectedIndex=-1,Margin=new Thickness(0,0,0,10)};panel.Children.Add(devices);
                var ok=new Button{Content="Load installed apps",IsEnabled=false};panel.Children.Add(ok);devices.SelectionChanged+=(_,_)=>ok.IsEnabled=devices.SelectedItem!=null;
                ok.Click+=(_,_)=>dialog.DialogResult=true;dialog.Content=panel;
                if(dialog.ShowDialog()!=true||devices.SelectedItem is not string selected)return;udid=selected;
            }
            InventoryStatus.Text="Loading installed apps over trusted USB…";
            string helper=Path.Combine(AppContext.BaseDirectory,"Inventory","NextPhoneInventory.exe");
            usbApps=await UsbAppInventory.Load(helper,udid,automationStop.Token);
            inventoryUdid=udid;appIcons.Clear();
            InventoryStatus.Text=$"{usbApps.Length} installed entries · {usbApps.Count(a=>!string.IsNullOrWhiteSpace(a.IconBase64))} device icons · System components hidden by default.";
            UpdateNotificationViews();
        }catch(Exception ex){InventoryStatus.Text="USB app inventory: "+ex.Message;}
        finally{inventoryLoading=false;}
    }
    private void CopyCode(object sender, RoutedEventArgs e) {
        if (server == null) return; var ip = Addresses.SelectedItem as string ?? "127.0.0.1";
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
            previousRows=rows;var selected=(FileRows.SelectedItem as FileRow)?.Id;
            FileRows.ItemsSource=rows;FileRows.SelectedItem=rows.FirstOrDefault(r=>r.Id==selected);FileCount.Text=$"{rows.Length} files · Drop files here";
        }catch(Exception ex){Footer.Text=ex.Message;}
    }
    private void OpenSelectedFile(object sender,System.Windows.Input.MouseButtonEventArgs e){
        if(FileRows.SelectedItem is not FileRow row||row.SavedPath==null||!File.Exists(row.SavedPath))return;
        try{System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo{FileName=row.SavedPath,UseShellExecute=true});}
        catch(Exception ex){Footer.Text=ex.Message;}
    }
    private void FilesDragOver(object sender,System.Windows.DragEventArgs e){
        e.Effects=e.Data.GetDataPresent(System.Windows.DataFormats.FileDrop)?System.Windows.DragDropEffects.Copy:System.Windows.DragDropEffects.None;
        DropArea.BorderBrush=e.Effects==System.Windows.DragDropEffects.Copy?System.Windows.Media.Brushes.RoyalBlue:System.Windows.Media.Brushes.Transparent;e.Handled=true;
    }
    private void FilesDragLeave(object sender,System.Windows.DragEventArgs e){DropArea.BorderBrush=System.Windows.Media.Brushes.Transparent;}
    private async void FilesDrop(object sender,System.Windows.DragEventArgs e){
        DropArea.BorderBrush=System.Windows.Media.Brushes.Transparent;e.Handled=true;
        if(e.Data.GetData(System.Windows.DataFormats.FileDrop) is string[] paths)await QueueFiles(paths);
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
        var aiButton=new Button{Content="AI API settings…",Padding=new Thickness(12,8,12,8),HorizontalAlignment=HorizontalAlignment.Left,Margin=new Thickness(0,0,0,12)};
        aiButton.Click+=(_,_)=>ConfigureAI(settings);panel.Children.Add(aiButton);
        var done=new Button{Content="Done",Padding=new Thickness(12,8,12,8),HorizontalAlignment=HorizontalAlignment.Right,IsDefault=true};
        done.Click+=(_,_)=>settings.Close();panel.Children.Add(done);settings.Content=panel;settings.ShowDialog();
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
    private void OpenReceiveFolder(object sender,RoutedEventArgs e){
        if(receiveFolder?.Folder is not string path){OpenSettings(sender,e);return;}
        try{if(!Directory.Exists(path))throw new DirectoryNotFoundException("Receive folder unavailable. Update Settings.");System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo{FileName=path,UseShellExecute=true});}
        catch(Exception ex){Footer.Text=ex.Message;}
    }
    private async void TryFolderSync(){
        if(closing||server==null||!folderSyncEnabled||folderScanRunning||receiveFolder?.Folder is not string path||DateTime.UtcNow<nextFolderScan)return;
        folderScanRunning=true;nextFolderScan=DateTime.UtcNow.AddSeconds(3);
        try{var hub=server.Files;await Task.Run(()=>hub.ScanFolder(path));}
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
    private async void OnClosing(object? sender, CancelEventArgs e) { if (closing) return; e.Cancel = true; closing = true; automationStop.Cancel(); mirror?.Close();notificationDevice=null;ancs.Dispose();timer.Stop(); if(tray!=null){tray.Visible=false;tray.Dispose();tray=null;} try { if (server != null) await server.Stop(); } catch { } finally { Close(); } }
}
