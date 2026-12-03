using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Shapes;

namespace NextPhoneLink;

// Separate, transparent, phone-sized window. No remote input, no artificial
// notch overlay, no large desktop canvas. Capture stays in memory.
internal sealed class PhonePreviewWindow : Window
{
    private readonly ImageBrush image=new(){Stretch=Stretch.Fill};
    private readonly Rectangle display=new(){RadiusX=25,RadiusY=25,Fill=Brushes.Black};
    private readonly Border handset;
    private readonly TextBlock placeholder=new(){Text="Connecting USB…",Foreground=Brushes.White,FontSize=14,TextWrapping=TextWrapping.Wrap,HorizontalAlignment=HorizontalAlignment.Center,VerticalAlignment=VerticalAlignment.Center,Margin=new Thickness(20)};
    private readonly MenuItem copyItem;
    private readonly MenuItem statusItem;
    private readonly Action copy;
    private readonly Viewbox frame=new(){Stretch=Stretch.Uniform};
    private readonly Grid surface=new(){Width=340,Height=738};
    private double ratio=2556d/1179d;
    private string status="Connecting USB…";

    public PhonePreviewWindow(Action copy)
    {
        this.copy=copy;
        Title="Next Phone Link · iPhone";
        WindowStyle=WindowStyle.None;AllowsTransparency=true;Background=Brushes.Transparent;
        ResizeMode=ResizeMode.NoResize;ShowInTaskbar=true;
        WindowStartupLocation=WindowStartupLocation.CenterScreen;
        var area=SystemParameters.WorkArea;
        Height=Math.Min(790,area.Height*0.93);
        Width=Height/ratio+16;
        MinHeight=280;MinWidth=140;
        handset=new Border{CornerRadius=new CornerRadius(34),BorderThickness=new Thickness(2),BorderBrush=new SolidColorBrush(Color.FromRgb(108,119,135)),Background=new SolidColorBrush(Color.FromRgb(14,16,20)),Padding=new Thickness(7)};
        var screen=new Grid();
        screen.Children.Add(display);screen.Children.Add(placeholder);
        // Controls remain outside the captured content, in a compact overlay.
        var controls=new Border{Background=new SolidColorBrush(Color.FromArgb(225,22,26,35)),CornerRadius=new CornerRadius(0,0,12,12),HorizontalAlignment=HorizontalAlignment.Right,VerticalAlignment=VerticalAlignment.Top,Margin=new Thickness(0,0,9,0),Padding=new Thickness(3)};
        var buttons=new StackPanel{Orientation=Orientation.Horizontal};controls.Child=buttons;
        Button Make(string label,string tip,Action act){
            var button=new Button{Content=label,ToolTip=tip,Width=29,Height=29,Margin=new Thickness(1),Padding=new Thickness(0),Background=Brushes.Transparent,BorderThickness=new Thickness(0),Foreground=Brushes.White,FontSize=15,Cursor=Cursors.Hand,Focusable=false};
            button.Click+=(_,_)=>act();buttons.Children.Add(button);return button;
        }
        Make("▢","Copy screenshot (Ctrl+C)",()=>copy());
        Make("−","Minimize",()=>WindowState=WindowState.Minimized);
        Make("×","Close preview",()=>Close());
        screen.Children.Add(controls);
        handset.Child=screen;surface.Children.Add(handset);
        frame.Child=surface;Content=frame;
        // Bilinear sampling avoids costly high-quality resampling on every live frame.
        RenderOptions.SetBitmapScalingMode(display,BitmapScalingMode.Linear);
        var menu=new ContextMenu();
        statusItem=new MenuItem{Header=status,IsEnabled=false};menu.Items.Add(statusItem);menu.Items.Add(new Separator());
        copyItem=new MenuItem{Header="Copy screenshot    Ctrl+C",IsEnabled=false};copyItem.Click+=(_,_)=>copy();menu.Items.Add(copyItem);
        MenuItem Add(string label,Action action){var item=new MenuItem{Header=label};item.Click+=(_,_)=>action();menu.Items.Add(item);return item;}
        Add("Increase size    +",()=>ScaleWindow(1.15));Add("Decrease size    −",()=>ScaleWindow(1/1.15));Add("Fit to screen",()=>ResizeTo(Math.Min(790,SystemParameters.WorkArea.Height*0.93)));
        var pin=Add("Always on top",()=>{});pin.IsCheckable=true;pin.Checked+=(_,_)=>Topmost=true;pin.Unchecked+=(_,_)=>Topmost=false;
        Add("Minimize",()=>WindowState=WindowState.Minimized);Add("Close",()=>Close());
        surface.ContextMenu=menu;
        surface.MouseLeftButtonDown+=(_,e)=>{if(e.ButtonState==MouseButtonState.Pressed&&e.OriginalSource is not Button){try{DragMove();}catch(InvalidOperationException){}}};
        surface.MouseWheel+=(_,e)=>{ScaleWindow(e.Delta>0?1.10:1/1.10);e.Handled=true;};
        PreviewKeyDown+=(_,e)=>{
            if(e.Key==Key.Escape){Close();e.Handled=true;}
            else if(e.Key==Key.C&&Keyboard.Modifiers.HasFlag(ModifierKeys.Control)){if(copyItem.IsEnabled)copy();e.Handled=true;}
            else if(e.Key==Key.Add||e.Key==Key.OemPlus){ScaleWindow(1.15);e.Handled=true;}
            else if(e.Key==Key.Subtract||e.Key==Key.OemMinus){ScaleWindow(1/1.15);e.Handled=true;}
        };
    }
    private void ScaleWindow(double factor)=>ResizeTo(Height*factor);
    private void ResizeTo(double height)
    {
        var area=SystemParameters.WorkArea;
        double outerRatio=(ratio*322+18)/340;
        Height=Math.Clamp(height,280,Math.Min(area.Height,area.Width*outerRatio));
        Width=Height/outerRatio;
    }
    public void ShowFrame(BitmapSource? bitmap)
    {
        if(bitmap!=null){
            double next=(double)bitmap.PixelHeight/bitmap.PixelWidth;
            if(Math.Abs(next-ratio)>0.01){ratio=next;surface.Height=322*ratio+18;ResizeTo(Height);}
            image.ImageSource=bitmap;if(!ReferenceEquals(display.Fill,image))display.Fill=image;if(placeholder.Visibility!=Visibility.Collapsed)placeholder.Visibility=Visibility.Collapsed;if(!copyItem.IsEnabled)copyItem.IsEnabled=true;
        }else{
            image.ImageSource=null;display.Fill=Brushes.Black;placeholder.Visibility=Visibility.Visible;copyItem.IsEnabled=false;placeholder.Text=status;
        }
    }
    public void SetStatus(string message){status=message;statusItem.Header=message;if(placeholder.Visibility==Visibility.Visible)placeholder.Text=message;}
    public void SetStopped(){placeholder.Text=status+"\nClose this window to restart.";copyItem.IsEnabled=false;}
}
