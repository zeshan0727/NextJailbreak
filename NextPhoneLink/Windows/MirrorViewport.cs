using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Shapes;

namespace NextPhoneLink;

// A native screenshot is never downsampled for storage or clipboard. The
// visual surface scales it to fit; the actual-pixels mode provides scrolling.
internal sealed class MirrorViewport : UserControl
{
    private readonly Grid root = new();
    private readonly Viewbox fit = new(){Stretch=Stretch.Uniform, StretchDirection=StretchDirection.Both};
    private readonly ScrollViewer scroll = new(){HorizontalScrollBarVisibility=ScrollBarVisibility.Auto, VerticalScrollBarVisibility=ScrollBarVisibility.Auto};
    private readonly Border shell = new(){Background=new SolidColorBrush(Color.FromRgb(15,18,25)),BorderBrush=new SolidColorBrush(Color.FromRgb(105,119,140)),BorderThickness=new Thickness(2),Padding=new Thickness(8),CornerRadius=new CornerRadius(34),HorizontalAlignment=HorizontalAlignment.Center,VerticalAlignment=VerticalAlignment.Center};
    private readonly Rectangle screen = new(){RadiusX=24,RadiusY=24};
    private readonly ImageBrush brush = new(){Stretch=Stretch.Fill};
    private readonly TextBlock empty = new(){Text="Start USB preview",Foreground=Brushes.LightGray,HorizontalAlignment=HorizontalAlignment.Center,VerticalAlignment=VerticalAlignment.Center,FontSize=18};
    private BitmapSource? current;
    public bool ActualPixels { get; private set; }
    public MirrorViewport()
    {
        shell.Child=screen;screen.Fill=brush;
        RenderOptions.SetBitmapScalingMode(screen,BitmapScalingMode.HighQuality);
        root.Children.Add(fit);root.Children.Add(scroll);root.Children.Add(empty);
        fit.Child=shell;fit.Visibility=Visibility.Collapsed;scroll.Visibility=Visibility.Collapsed;
        Content=root;SizeChanged+=(_,_)=>{if(ActualPixels)UpdateDimensions();};
    }
    public void ShowFrame(BitmapSource? source)
    {
        bool dimensionsChanged=current?.PixelWidth!=source?.PixelWidth||current?.PixelHeight!=source?.PixelHeight;
        current=source;brush.ImageSource=source;
        empty.Visibility=source==null?Visibility.Visible:Visibility.Collapsed;
        fit.Visibility=source!=null&&!ActualPixels?Visibility.Visible:Visibility.Collapsed;
        scroll.Visibility=source!=null&&ActualPixels?Visibility.Visible:Visibility.Collapsed;
        if(dimensionsChanged)UpdateDimensions();
    }
    public void ToggleZoom()
    {
        ActualPixels=!ActualPixels;
        if(ActualPixels){fit.Child=null;scroll.Content=shell;}
        else{scroll.Content=null;fit.Child=shell;}
        UpdateDimensions();
        ShowFrame(current);
    }
    private void UpdateDimensions()
    {
        if(current==null||current.PixelWidth<=0||current.PixelHeight<=0)return;
        var dpi=VisualTreeHelper.GetDpi(this);
        // Design dimensions keep the bezel proportional in fit mode and scale
        // the screenshot itself to exactly one source pixel per monitor pixel.
        double width=ActualPixels?current.PixelWidth/dpi.DpiScaleX:420;
        double height=ActualPixels?current.PixelHeight/dpi.DpiScaleY:width*current.PixelHeight/current.PixelWidth;
        double scale=Math.Min(width,height)/420;
        screen.Width=width;screen.Height=height;
        screen.RadiusX=24*scale;screen.RadiusY=24*scale;
        shell.Padding=new Thickness(8*scale);
        shell.CornerRadius=new CornerRadius(34*scale);
        shell.BorderThickness=new Thickness(2*scale);
    }
}
