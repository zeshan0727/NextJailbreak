using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
namespace NextPhoneLink;
internal sealed class PhoneMirrorWindow:Window {
    private readonly PhoneControl control;
    private readonly CancellationTokenSource stop=new();
    private readonly SemaphoreSlim serial=new(1,1);
    private readonly SemaphoreSlim inputGate=new(1,1);
    private int pendingInputs, inputRevision;
    private bool disconnected;
    private Task? runTask;
    private readonly Image screen=new(){Stretch=Stretch.Uniform,Focusable=true,ClipToBounds=true};
    private readonly TextBlock status=new(){TextWrapping=TextWrapping.Wrap,Margin=new Thickness(6)};
    private readonly TextBox composer=new(){MinWidth=150,AcceptsReturn=false,MaxLength=64,Margin=new Thickness(4)};
    private readonly string bundle;
    private Point? down;
    private DateTime downAt;
    private bool started,ended;
    private readonly TextBlock inputStatus=new(){TextWrapping=TextWrapping.Wrap,Margin=new Thickness(6,0,6,4),Foreground=Brushes.DimGray};
    private readonly Button launch=new(){Content="Open selected app",IsEnabled=false,Padding=new Thickness(9,5,9,5),Margin=new Thickness(4)};
    private int displayedFrames;
    public PhoneMirrorWindow(string udid,string bundle,string name,string code){
        this.bundle=bundle;control=new PhoneControl(udid,code);
        Title=name.TrimStart('\uFEFF','\u200E','\u200F').Replace("â€Ž","")+" - iPhone live control";Width=460;Height=870;MinWidth=320;MinHeight=460;Background=Brushes.White;
        var dock=new DockPanel{Margin=new Thickness(10)};
        DockPanel.SetDock(status,Dock.Top);dock.Children.Add(status);
        DockPanel.SetDock(inputStatus,Dock.Top);dock.Children.Add(inputStatus);
        var row=new StackPanel{Orientation=Orientation.Horizontal};
        launch.Click+=async(_,_)=>{launch.IsEnabled=false;try{await Input(()=>control.Launch(bundle,stop.Token));}finally{launch.IsEnabled=started&&!ended;}};row.Children.Add(launch);
        var end=new Button{Content="Stop",Padding=new Thickness(9,5,9,5),Margin=new Thickness(4)};
        end.Click+=(_,_)=>Close();row.Children.Add(end);
        DockPanel.SetDock(row,Dock.Bottom);dock.Children.Add(row);
        var typing=new DockPanel();
        var send=new Button{Content="Type on iPhone",Padding=new Thickness(7),Margin=new Thickness(4)};
        send.Click+=async(_,_)=>{var text=composer.Text;if(await Input(()=>control.Type(text,stop.Token)))composer.Clear();};
        DockPanel.SetDock(send,Dock.Right);typing.Children.Add(send);typing.Children.Add(composer);
        DockPanel.SetDock(typing,Dock.Bottom);dock.Children.Add(typing);
        var border=new Border{Background=Brushes.Black,CornerRadius=new CornerRadius(12),Padding=new Thickness(4),Child=screen};
        dock.Children.Add(border);Content=dock;
        screen.MouseLeftButtonDown+=(_,e)=>{if(!started)return;var p=Position(e.GetPosition(screen));if(p==null){inputStatus.Text="Click inside the visible phone image.";return;}screen.Focus();down=p;downAt=DateTime.UtcNow;screen.CaptureMouse();};
        screen.MouseLeftButtonUp+=async(_,e)=>{if(down is not Point first)return;e.Handled=true;down=null;screen.ReleaseMouseCapture();var last=Position(e.GetPosition(screen));if(last==null)return;int duration=(int)(DateTime.UtcNow-downAt).TotalMilliseconds;await Input(()=>control.Gesture(first.X,first.Y,last.Value.X,last.Value.Y,duration,stop.Token));};
        screen.LostMouseCapture+=(_,_)=>down=null;
        screen.PreviewTextInput+=async(_,e)=>{if(!started)return;e.Handled=true;await Input(()=>control.Type(e.Text,stop.Token));};
        screen.PreviewKeyDown+=async(_,e)=>{if(!started)return;string? text=e.Key switch{Key.Back=>"\uE003",Key.Return=>"\n",Key.Tab=>"\t",_=>null};if(text!=null){e.Handled=true;await Input(()=>control.Type(text,stop.Token));}};
        screen.MouseWheel+=async(_,e)=>{var p=Position(e.GetPosition(screen));if(p==null)return;e.Handled=true;double endY=Math.Clamp(p.Value.Y+(e.Delta>0?0.32:-0.32),0.03,0.97);await Input(()=>control.Gesture(p.Value.X,p.Value.Y,p.Value.X,endY,260,stop.Token));};
        Loaded+=(_,_)=>{runTask??=Run();};
        Closed+=async(_,_)=>{ended=true;started=false;stop.Cancel();try{if(runTask!=null)await runTask;}catch{}await inputGate.WaitAsync();try{await control.End();}finally{inputGate.Release();}};
    }
    private Point? Position(Point p){
        if(screen.Source is not BitmapSource b||screen.ActualWidth<=0||screen.ActualHeight<=0)return null;
        // Map letterboxed image to normalized screen coordinates. Disable mismatched rotation until refreshed.
        double scale=Math.Min(screen.ActualWidth/b.PixelWidth,screen.ActualHeight/b.PixelHeight);
        double w=b.PixelWidth*scale,h=b.PixelHeight*scale;
        double x=(p.X-(screen.ActualWidth-w)/2)/w,y=(p.Y-(screen.ActualHeight-h)/2)/h;
        if(x<0||x>1||y<0||y>1||Math.Abs((double)b.PixelWidth/b.PixelHeight-control.Width/control.Height)>0.12)return null;
        return new Point(x,y);
    }
    private async Task<bool> Input(Func<Task> operation){
        if(!started||ended||disconnected)return false;
        if(pendingInputs>=2){inputStatus.Text="Finish the current action before sending another.";return false;}
        pendingInputs++;
        var queued=System.Diagnostics.Stopwatch.StartNew();
        bool acquired=false;
        try{
            await inputGate.WaitAsync(stop.Token);acquired=true;
            if(queued.ElapsedMilliseconds>850){inputStatus.Text="Queued input expired; try again on the current screen.";return false;}
            if(!started||ended||disconnected)return false;
            inputRevision++;
            inputStatus.Text="Sending input...";
            await operation();
            inputStatus.Text="Input sent";
            return true;
        }catch(OperationCanceledException){return false;}
        catch(Exception ex){
            if(!ended){
                inputStatus.Text=ex.Message;
                if(ex is IOException&&ex.Message.Contains("timed out",StringComparison.OrdinalIgnoreCase)){
                    disconnected=true;started=false;launch.IsEnabled=false;screen.Source=null;
                    status.Text="Disconnected: "+ex.Message;status.Foreground=Brushes.Firebrick;
                    stop.Cancel();
                }
            }
            return false;
        }finally{
            if(acquired)inputGate.Release();
            pendingInputs--;
        }
    }
    private async Task Run(){
        try{
            status.Text="Checking Go-iOS and mounted developer image...";
            await control.PrepareCapture(stop.Token);
            status.Text="Connecting to on-device RootHide control session over USB...";
            await serial.WaitAsync(stop.Token);
            try{await control.Start(bundle,stop.Token);status.Text="USB paired | Checking initial screen before app launch...";}finally{serial.Release();}
            while(!stop.IsCancellationRequested){
                // Capture and command transport have separate locks.
                {
                    await serial.WaitAsync(stop.Token);
                    try{
                        if(displayedFrames==0)status.Text="USB paired | Waiting for first screen image...";
                        int revision=inputRevision;
                        var bytes=await control.Screenshot(stop.Token);
                        if(revision!=inputRevision)continue;
                        var bitmap=new BitmapImage();using(var stream=new MemoryStream(bytes)){bitmap.BeginInit();bitmap.CacheOption=BitmapCacheOption.OnLoad;bitmap.StreamSource=stream;bitmap.EndInit();}bitmap.Freeze();screen.Source=bitmap;displayedFrames++;started=true;launch.IsEnabled=true;
                        status.Text="Connected - Live | USB";status.Foreground=Brushes.SeaGreen;
                        if(displayedFrames==1)inputStatus.Text="Click the phone image, drag to swipe, or type.";
                    }finally{serial.Release();}
                }
                await Task.Delay(20,stop.Token);
            }
        }catch(OperationCanceledException)when(stop.IsCancellationRequested){}catch(Exception ex){if(!ended){status.Foreground=Brushes.Firebrick;status.Text="Disconnected: "+ex.Message+" Tap Phone Control and reconnect.";screen.Source=null;launch.IsEnabled=false;}disconnected=true;started=false;stop.Cancel();await inputGate.WaitAsync();try{await control.End();}finally{inputGate.Release();}}
    }
}
