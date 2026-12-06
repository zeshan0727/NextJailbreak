using System.IO;
using System.Diagnostics;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using Windows.Devices.Enumeration;
using Windows.Devices.Scanners;
using Windows.Storage;
using Windows.Foundation;
using Windows.Graphics.Printing;
namespace NextPhoneLink;

internal sealed class ScannerWindow : Window
{
    private readonly string folder,settingsPath;
    private readonly Action<string[]> saved;
    private readonly ComboBox devices=new(){DisplayMemberPath="Name",MinHeight=28};
    private readonly ComboBox source=Choices("Flatbed","Document feeder","Auto / driver");
    private readonly ComboBox dpi=Choices("Driver default","150","200","300","400","600","1200");
    private readonly ComboBox color=Choices("Driver default","Color","Grayscale","Black and white");
    private readonly ComboBox paper=Choices("Driver default","A4","Letter","Legal","Full scan area");
    private readonly ComboBox format=Choices("PDF","PNG","JPEG","TIFF");
    private readonly ComboBox pdfQuality=Choices("Balanced · recommended","Compact · smaller file","High detail","Original · may be very large");
    private readonly bool quick;
    private readonly ComboBox pages=Choices("1","5","10","20","50","All pages");
    private readonly CheckBox duplex=new(){Content="Double-sided (duplex)"},crop=new(){Content="Automatic crop"};
    private readonly CheckBox open=new(){Content="Open completed scan",IsChecked=true};
    private readonly Slider brightness=new(){Minimum=-100,Maximum=100,TickFrequency=10,IsSnapToTickEnabled=true};
    private readonly Slider contrast=new(){Minimum=-100,Maximum=100,TickFrequency=10,IsSnapToTickEnabled=true};
    private readonly TextBox filename=new(){MaxLength=120};
    private readonly TextBlock status=new(){Text="Detecting scanners…",TextWrapping=TextWrapping.Wrap,Margin=new Thickness(0,8,0,8)};
    private readonly TextBlock capabilities=new(){TextWrapping=TextWrapping.Wrap,Margin=new Thickness(0,4,0,8)};
    private readonly ProgressBar progress=new(){Height=5,IsIndeterminate=true,Visibility=Visibility.Collapsed};
    private readonly ListBox outputs=new(){MaxHeight=110,MinHeight=35};
    private readonly StackPanel options=new();
    private readonly Button scan=new(){Content="Scan and save",Padding=new Thickness(15,8,15,8),IsEnabled=false};
    private readonly Button cancel=new(){Content="Cancel",IsEnabled=false,Padding=new Thickness(12,8,12,8)};
    private IAsyncOperationWithProgress<ImageScannerScanResult,uint>? operation;
    private bool busy,refreshing,cancelRequested;
    private sealed record Preferences(string DeviceId="",int Source=0,int Dpi=3,int Color=1,int Paper=1,int Format=0,int Pages=5,bool Duplex=false,bool Crop=false,double Brightness=0,double Contrast=0,bool Open=true,int PdfQuality=0);
    private Preferences preferences=new();
    private static ComboBox Choices(params string[] values)=>new(){ItemsSource=values,SelectedIndex=0,MinHeight=28};
    private static string Choice(ComboBox c)=>c.SelectedItem as string??"";
    private static void Select(ComboBox c,int i)=>c.SelectedIndex=Math.Clamp(i,0,c.Items.Count-1);
    private static string NewName()=>"Scan-"+DateTime.Now.ToString("yyyy-MM-dd-HHmmss");
    public ScannerWindow(string destination,string settings,Action<string[]> saved,bool quick=false)
    {
        folder=destination;settingsPath=settings;this.saved=saved;this.quick=quick;
        Title="Next Phone Link · Document scanner";Width=560;Height=790;MinWidth=450;MinHeight=480;
        WindowStartupLocation=WindowStartupLocation.CenterOwner;Background=System.Windows.Media.Brushes.White;
        try{if(File.Exists(settingsPath))preferences=JsonSerializer.Deserialize<Preferences>(File.ReadAllText(settingsPath))??new();}catch{}
        var root=new DockPanel{Margin=new Thickness(20)};
        var footer=new StackPanel();DockPanel.SetDock(footer,Dock.Bottom);root.Children.Add(footer);
        footer.Children.Add(progress);footer.Children.Add(status);
        var buttons=new WrapPanel{HorizontalAlignment=HorizontalAlignment.Right};buttons.Children.Add(cancel);buttons.Children.Add(scan);footer.Children.Add(buttons);
        var body=new ScrollViewer{VerticalScrollBarVisibility=ScrollBarVisibility.Auto};root.Children.Add(body);
        var stack=new StackPanel();body.Content=stack;
        stack.Children.Add(new TextBlock{Text="Document scanner",FontSize=24,FontWeight=FontWeights.SemiBold});
        stack.Children.Add(new TextBlock{Text="Scan directly from your installed Windows scanner.",Margin=new Thickness(0,5,0,10),TextWrapping=TextWrapping.Wrap});
        stack.Children.Add(new TextBlock{Text="SAVE TO PRESET FOLDER",FontSize=11,FontWeight=FontWeights.SemiBold});
        stack.Children.Add(new TextBlock{Text=folder,TextWrapping=TextWrapping.Wrap,Margin=new Thickness(0,4,0,12)});
        stack.Children.Add(options);
        void Field(string label,FrameworkElement control){options.Children.Add(new TextBlock{Text=label,FontWeight=FontWeights.Medium,Margin=new Thickness(0,7,0,3)});options.Children.Add(control);}
        Field("Scanner device",devices);
        var refresh=new Button{Content="Refresh connected scanners",HorizontalAlignment=HorizontalAlignment.Left,Margin=new Thickness(0,5,0,0)};
        refresh.Click+=async(_,_)=>await Refresh();options.Children.Add(refresh);options.Children.Add(capabilities);
        Select(source,preferences.Source);Select(dpi,preferences.Dpi);Select(color,preferences.Color);Select(paper,preferences.Paper);Select(format,preferences.Format);Select(pages,preferences.Pages);Select(pdfQuality,preferences.PdfQuality);
        duplex.IsChecked=preferences.Duplex;crop.IsChecked=preferences.Crop;brightness.Value=preferences.Brightness;contrast.Value=preferences.Contrast;open.IsChecked=preferences.Open;
        Field("Paper source",source);Field("Resolution (DPI)",dpi);Field("Color mode",color);Field("Paper size",paper);Field("Output format",format);Field("PDF compression",pdfQuality);
        options.Children.Add(new TextBlock{Text="Balanced: up to 300 DPI / about 3,500 pixels on the long edge, adaptive JPEG. Compact: up to 2,400 pixels. High detail: up to 5,000 pixels. Original keeps native output and may be very large.",TextWrapping=TextWrapping.Wrap,FontSize=11,Margin=new Thickness(0,4,0,5)});
        Field("Feeder page limit",pages);options.Children.Add(duplex);options.Children.Add(crop);
        void Tone(string label,Slider slider){var t=new TextBlock{Text=label+" · "+slider.Value.ToString("0"),Margin=new Thickness(0,8,0,3)};slider.ValueChanged+=(_,_)=>t.Text=label+" · "+slider.Value.ToString("0");options.Children.Add(t);options.Children.Add(slider);}
        Tone("Brightness (relative to driver default)",brightness);Tone("Contrast (relative to driver default)",contrast);
        filename.Text=NewName();Field("File name (without extension)",filename);options.Children.Add(open);
        stack.Children.Add(new TextBlock{Text="Completed scans",FontWeight=FontWeights.SemiBold,Margin=new Thickness(0,14,0,5)});
        stack.Children.Add(outputs);outputs.MouseDoubleClick+=(_,_)=>{if(outputs.SelectedItem is string path)OpenFile(path);};
        var openFolder=new Button{Content="Open destination folder",HorizontalAlignment=HorizontalAlignment.Left};openFolder.Click+=(_,_)=>OpenFile(folder);stack.Children.Add(openFolder);
        scan.Click+=async(_,_)=>await Scan();
        cancel.Click+=(_,_)=>{cancelRequested=true;cancel.IsEnabled=false;status.Text="Cancelling… the scanner driver may take a moment.";try{operation?.Cancel();}catch{}};
        devices.SelectionChanged+=async(_,_)=>{if(!refreshing&&!busy)await Describe();};
        source.SelectionChanged+=(_,_)=>UpdateControls();
        format.SelectionChanged+=(_,_)=>UpdateControls();
        Loaded+=async(_,_)=>{await Refresh();if(this.quick){
            if(devices.SelectedItem is DeviceInformation d && ((preferences.DeviceId.Length>0&&d.Id==preferences.DeviceId)||(preferences.DeviceId.Length==0&&devices.Items.Count==1)))await Scan();
            else status.Text="Quick Scan needs your saved scanner or an unambiguous single scanner. Select a device and click Scan and save once.";
        }};
        Closing+=(_,e)=>{if(busy){e.Cancel=true;status.Text="Cancel or finish the current scan before closing.";}};Content=root;UpdateControls();
    }
    private void UpdateControls(){
        bool auto=source.SelectedIndex==2,feeder=source.SelectedIndex==1;
        dpi.IsEnabled=color.IsEnabled=paper.IsEnabled=brightness.IsEnabled=contrast.IsEnabled=crop.IsEnabled=!auto;
        pages.IsEnabled=duplex.IsEnabled=feeder;
        pdfQuality.IsEnabled=format.SelectedIndex==0;
        scan.IsEnabled=!busy&&!refreshing&&devices.SelectedItem is DeviceInformation;
    }
    private async Task Refresh(){
        if(busy||refreshing)return;
        refreshing=true;options.IsEnabled=false;scan.IsEnabled=false;status.Text="Detecting installed scanners…";
        try{
            string id=(devices.SelectedItem as DeviceInformation)?.Id??preferences.DeviceId;
            var found=await DeviceInformation.FindAllAsync(DeviceClass.ImageScanner);
            var list=found.Where(x=>x.IsEnabled).ToArray();devices.ItemsSource=list;
            devices.SelectedItem=list.FirstOrDefault(x=>x.Id==id)??list.FirstOrDefault();
            status.Text=list.Length==0?"No scanner detected. Check Windows Printers & scanners and the installed driver.":$"{list.Length} scanner(s) available.";
        }catch(Exception ex){status.Text="Scanner discovery: "+ex.Message;}
        finally{refreshing=false;options.IsEnabled=true;UpdateControls();}
        await Describe();
    }
    private async Task Describe(){
        if(devices.SelectedItem is not DeviceInformation d){capabilities.Text="";return;}
        try{
            var s=await ImageScanner.FromIdAsync(d.Id);
            if((devices.SelectedItem as DeviceInformation)?.Id!=d.Id)return;
            if(s==null){capabilities.Text="Scanner unavailable.";return;}
            var supported=new List<string>();
            if(s.IsScanSourceSupported(ImageScannerScanSource.Flatbed))supported.Add("Flatbed");
            if(s.IsScanSourceSupported(ImageScannerScanSource.Feeder))supported.Add(s.FeederConfiguration.CanScanDuplex?"Feeder + duplex":"Feeder");
            if(s.IsScanSourceSupported(ImageScannerScanSource.AutoConfigured))supported.Add("Auto-configured");
            if((source.SelectedIndex==0&&!s.IsScanSourceSupported(ImageScannerScanSource.Flatbed))||(source.SelectedIndex==1&&!s.IsScanSourceSupported(ImageScannerScanSource.Feeder))||(source.SelectedIndex==2&&!s.IsScanSourceSupported(ImageScannerScanSource.AutoConfigured)))
                source.SelectedIndex=s.IsScanSourceSupported(ImageScannerScanSource.Flatbed)?0:s.IsScanSourceSupported(ImageScannerScanSource.Feeder)?1:2;
            capabilities.Text=string.Join(" · ",supported);
        }catch(Exception ex){capabilities.Text="Device details: "+ex.Message;}
    }
    private void SavePreferences(DeviceInformation d){
        preferences=new(d.Id,source.SelectedIndex,dpi.SelectedIndex,color.SelectedIndex,paper.SelectedIndex,format.SelectedIndex,pages.SelectedIndex,duplex.IsChecked==true,crop.IsChecked==true,brightness.Value,contrast.Value,open.IsChecked==true,pdfQuality.SelectedIndex);
        try{File.WriteAllText(settingsPath+".tmp",JsonSerializer.Serialize(preferences));File.Move(settingsPath+".tmp",settingsPath,true);}catch{}
    }
    private static int ToneValue(int normal,int min,int max,int step,double percent){
        if(percent==0||min>=max)return normal;
        double raw=normal+(percent>0?max-normal:normal-min)*percent/100;
        int increment=Math.Max(1,step);return Math.Clamp(min+(int)Math.Round((raw-min)/increment)*increment,min,max);
    }
    private void Configure(IImageScannerSourceConfiguration c){
        if(dpi.SelectedIndex!=0&&float.TryParse(Choice(dpi),out float n)){
            var min=c.MinResolution;var max=c.MaxResolution;
            c.DesiredResolution=new ImageScannerResolution{DpiX=Math.Clamp(n,min.DpiX,max.DpiX),DpiY=Math.Clamp(n,min.DpiY,max.DpiY)};
        }
        if(color.SelectedIndex!=0){
            var mode=color.SelectedIndex==1?ImageScannerColorMode.Color:color.SelectedIndex==2?ImageScannerColorMode.Grayscale:ImageScannerColorMode.Monochrome;
            if(!c.IsColorModeSupported(mode))throw new IOException("Selected color mode is unsupported. Choose Driver default or another mode.");c.ColorMode=mode;
        }
        if(brightness.Value!=0)c.Brightness=ToneValue(c.DefaultBrightness,c.MinBrightness,c.MaxBrightness,(int)c.BrightnessStep,brightness.Value);
        if(contrast.Value!=0)c.Contrast=ToneValue(c.DefaultContrast,c.MinContrast,c.MaxContrast,(int)c.ContrastStep,contrast.Value);
        if(crop.IsChecked==true){
            if(!c.IsAutoCroppingModeSupported(ImageScannerAutoCroppingMode.SingleRegion))throw new IOException("Automatic crop is unsupported.");
            c.AutoCroppingMode=ImageScannerAutoCroppingMode.SingleRegion;
        }else if(c.IsAutoCroppingModeSupported(ImageScannerAutoCroppingMode.Disabled))c.AutoCroppingMode=ImageScannerAutoCroppingMode.Disabled;
    }
    private void Paper(IImageScannerSourceConfiguration c,ImageScannerFeederConfiguration? feeder){
        if(paper.SelectedIndex==0)return;
        if(feeder!=null&&paper.SelectedIndex!=4){
            var size=paper.SelectedIndex==1?PrintMediaSize.IsoA4:paper.SelectedIndex==2?PrintMediaSize.NorthAmericaLetter:PrintMediaSize.NorthAmericaLegal;
            if(!feeder.IsPageSizeSupported(size,PrintOrientation.Portrait))throw new IOException("Paper size unsupported by feeder. Choose Driver default.");
            if(feeder.CanAutoDetectPageSize)feeder.AutoDetectPageSize=false;
            feeder.PageOrientation=PrintOrientation.Portrait;feeder.PageSize=size;return;
        }
        if(crop.IsChecked==true)return;
        double width=paper.SelectedIndex==1?210/25.4:8.5;
        double height=paper.SelectedIndex==1?297/25.4:paper.SelectedIndex==3?14:11;
        var maximum=c.MaxScanArea;var minimum=c.MinScanArea;
        if(paper.SelectedIndex==4){width=maximum.Width;height=maximum.Height;}
        if(width>maximum.Width+.04||height>maximum.Height+.04||width<minimum.Width||height<minimum.Height)throw new IOException("Selected paper size exceeds scanner area. Choose Driver default.");
        c.SelectedScanRegion=new Windows.Foundation.Rect(0,0,Math.Min(width,maximum.Width),Math.Min(height,maximum.Height));
    }
    private async Task Scan(){
        if(busy||devices.SelectedItem is not DeviceInformation device)return;
        if(!Directory.Exists(folder)){status.Text="Preset folder unavailable. Update Phone Link Settings.";return;}
        busy=true;cancelRequested=false;options.IsEnabled=false;scan.IsEnabled=false;cancel.IsEnabled=true;progress.Visibility=Visibility.Visible;
        string temp=Path.Combine(Path.GetTempPath(),"NextPhoneLink-scan-"+Guid.NewGuid().ToString("N"));
        try{
            SavePreferences(device);Directory.CreateDirectory(temp);
            var s=await ImageScanner.FromIdAsync(device.Id)??throw new IOException("Scanner disconnected.");
            var selected=source.SelectedIndex==0?ImageScannerScanSource.Flatbed:source.SelectedIndex==1?ImageScannerScanSource.Feeder:ImageScannerScanSource.AutoConfigured;
            if(!s.IsScanSourceSupported(selected))throw new IOException("Selected paper source unsupported.");
            IImageScannerFormatConfiguration fmt;
            IImageScannerSourceConfiguration? cfg=null;
            if(selected==ImageScannerScanSource.Flatbed){cfg=s.FlatbedConfiguration;fmt=s.FlatbedConfiguration;Configure(cfg);Paper(cfg,null);}
            else if(selected==ImageScannerScanSource.Feeder){
                var feeder=s.FeederConfiguration;cfg=feeder;fmt=feeder;Configure(cfg);Paper(cfg,feeder);
                if(duplex.IsChecked==true&&!feeder.CanScanDuplex)throw new IOException("This scanner does not support duplex.");
                if(feeder.CanScanDuplex)feeder.Duplex=duplex.IsChecked==true;
                feeder.MaxNumberOfPages=pages.SelectedIndex==5?0u:uint.Parse(Choice(pages));
            }else fmt=s.AutoConfiguration;
            var requested=format.SelectedIndex==0?ImageScannerFormat.Pdf:format.SelectedIndex==1?ImageScannerFormat.Png:format.SelectedIndex==2?ImageScannerFormat.Jpeg:ImageScannerFormat.Tiff;
            int quality=pdfQuality.SelectedIndex;
            bool optimize=requested==ImageScannerFormat.Pdf&&quality!=3;
            // Always acquire page images for optimized PDFs; do not pass through opaque, oversized driver PDFs.
            var candidates=optimize?new[]{ImageScannerFormat.Png,ImageScannerFormat.Tiff,ImageScannerFormat.DeviceIndependentBitmap,ImageScannerFormat.Jpeg}:new[]{requested,ImageScannerFormat.Png,ImageScannerFormat.Tiff,ImageScannerFormat.DeviceIndependentBitmap,ImageScannerFormat.Jpeg};
            var supported=candidates.Where(fmt.IsFormatSupported).ToArray();
            if(supported.Length==0)throw new IOException(optimize?"Scanner cannot return page images for compressed PDF. Select Original PDF or a different source.":"No supported image transfer format.");
            var actual=supported[0];
            fmt.Format=actual;
            var dpiValue=cfg?.ActualResolution;
            string detail=dpiValue is ImageScannerResolution r?$" · actual {r.DpiX:0} × {r.DpiY:0} DPI":" · driver-selected resolution";
            status.Text="Scanning "+device.Name+detail+"…";
            var staging=await StorageFolder.GetFolderFromPathAsync(temp);
            if(cancelRequested)throw new OperationCanceledException();
            operation=s.ScanFilesToFolderAsync(selected,staging);
            operation.Progress=(_,count)=>Dispatcher.BeginInvoke(new Action(()=>{if(busy&&!cancelRequested)status.Text=$"Scanning · {count} file(s) acquired"+detail;}));
            var result=await operation;operation=null;cancel.IsEnabled=false;
            if(cancelRequested)throw new OperationCanceledException();
            var files=result.ScannedFiles.Select(x=>x.Path).ToArray();
            if(files.Length==0)throw new IOException("Scanner returned no pages.");
            status.Text="Saving "+Choice(format)+" to preset folder…";
            string name=filename.Text;bool openAfter=open.IsChecked==true;
            string[] completed=await Task.Run(()=>ScannerExport.Save(files,actual,requested,folder,name,dpiValue,quality));
            foreach(var file in completed)outputs.Items.Add(file);
            long total=completed.Sum(p=>new FileInfo(p).Length);
            status.Text=$"Saved {completed.Length} file(s) · {total/1048576d:0.00} MB"+detail+".";
            filename.Text=NewName();saved(completed);
            if(openAfter&&!quick)OpenFile(completed[0]);
            if(quick){busy=false;Close();}
        }catch(OperationCanceledException){status.Text="Scan cancelled. No completed scan was saved.";}
        catch(Exception ex){status.Text=cancelRequested?"Scan cancelled. No completed scan was saved.":$"Scan failed: {ex.Message} (0x{ex.HResult:X8})";}
        finally{operation=null;busy=false;cancel.IsEnabled=false;progress.Visibility=Visibility.Collapsed;options.IsEnabled=true;UpdateControls();try{Directory.Delete(temp,true);}catch{}}
    }
    private void OpenFile(string path){try{Process.Start(new ProcessStartInfo{FileName=path,UseShellExecute=true});}catch(Exception ex){status.Text="Open: "+ex.Message;}}
}
