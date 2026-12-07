using System.IO;
using System.IO.Compression;
using System.Globalization;
using System.Text;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using Windows.Devices.Scanners;
namespace NextPhoneLink;

internal static class ScannerExport
{
    private static string Stem(string input){
        var name=new string(input.Trim().Select(c=>Path.GetInvalidFileNameChars().Contains(c)?'_':c).ToArray()).TrimEnd(' ','.');
        if(string.IsNullOrWhiteSpace(name))name="Scan-"+DateTime.Now.ToString("yyyy-MM-dd-HHmmss");
        if(name.Length>100)name=name[..100];
        return Path.GetFileNameWithoutExtension(ReceiveFolder.SafeName(name+".pdf"));
    }
    private static string Extension(ImageScannerFormat format)=>format switch{ImageScannerFormat.Pdf=>".pdf",ImageScannerFormat.Png=>".png",ImageScannerFormat.Jpeg=>".jpg",ImageScannerFormat.Tiff=>".tiff",_=>throw new IOException("Unsupported output format.")};
    private static IEnumerable<BitmapSource> Frames(string path){
        using var input=File.OpenRead(path);
        var decoder=BitmapDecoder.Create(input,BitmapCreateOptions.PreservePixelFormat,BitmapCacheOption.OnLoad);
        foreach(var frame in decoder.Frames){if((long)frame.PixelWidth*frame.PixelHeight>150_000_000)throw new IOException("Page is too large. Select a smaller area or lower DPI.");yield return frame;}
    }
    public static string[] Save(string[] files,ImageScannerFormat actual,ImageScannerFormat requested,string folder,string filename,ImageScannerResolution? dpi,int pdfQuality=0){
        if(!Directory.Exists(folder))throw new DirectoryNotFoundException("Preset scan folder unavailable.");
        if(files.Length==0||files.Any(p=>!File.Exists(p)||new FileInfo(p).Length==0))throw new IOException("Scanner output missing or empty.");
        string stem=Stem(filename),extension=Extension(requested);
        var staged=new List<string>();var final=new List<string>();
        string Temp(){string p=Path.Combine(folder,".nextphonelink-scan-"+Guid.NewGuid().ToString("N")+".tmp");staged.Add(p);return p;}
        try{
            if(actual==requested){foreach(var file in files)File.Copy(file,Temp(),false);}
            else if(requested==ImageScannerFormat.Pdf){WritePdf(Temp(),files.SelectMany(Frames),dpi,pdfQuality);}
            else{
                foreach(var frame in files.SelectMany(Frames)){
                    BitmapEncoder encoder=requested switch{ImageScannerFormat.Png=>new PngBitmapEncoder(),ImageScannerFormat.Jpeg=>new JpegBitmapEncoder{QualityLevel=95},ImageScannerFormat.Tiff=>new TiffBitmapEncoder{Compression=TiffCompressOption.Lzw},_=>throw new IOException("Unsupported conversion.")};
                    encoder.Frames.Add(BitmapFrame.Create(frame));
                    using var stream=new FileStream(Temp(),FileMode.CreateNew,FileAccess.Write,FileShare.None);encoder.Save(stream);
                }
            }
            for(int i=0;i<staged.Count;i++){
                var name=staged.Count==1?stem:$"{stem}-{i+1:000}";
                bool moved=false;
                for(int suffix=0;suffix<10000;suffix++){
                    var path=Path.Combine(folder,name+(suffix==0?"":$" ({suffix})")+extension);
                    try{File.Move(staged[i],path,false);final.Add(path);moved=true;break;}
                    catch(IOException) when(File.Exists(path)||Directory.Exists(path)){}
                }
                if(!moved)throw new IOException("Too many duplicate scan file names.");
            }
            return final.ToArray();
        }catch{
            if(final.Count>0)throw new IOException("Some pages were saved before an output error: "+string.Join(", ",final));
            throw;
        }finally{foreach(var p in staged)try{File.Delete(p);}catch{}}
    }
    // Document-optimized JPEG PDF. Preserve physical page geometry, cap raster dimensions,
    // and adapt encoder quality to a per-page size goal rather than recompressing the entire PDF.
    internal static byte[] EncodeDocumentPage(BitmapSource image,int quality){
        int maxEdge=quality==1?2400:quality==2?5000:3508;
        int initial=quality==1?76:quality==2?93:88;
        int min=quality==1?60:quality==2?85:76;
        int budget=quality==1?300*1024:quality==2?1600*1024:650*1024;
        double factor=Math.Min(1d,(double)maxEdge/Math.Max(image.PixelWidth,image.PixelHeight));
        BitmapSource raster=factor<1?new TransformedBitmap(image,new ScaleTransform(factor,factor)):image;
        var rgb=new FormatConvertedBitmap(raster,PixelFormats.Bgr24,null,0);
        byte[] Encode(int q){
            var encoder=new JpegBitmapEncoder{QualityLevel=q};
            encoder.Frames.Add(BitmapFrame.Create(rgb));
            using var ms=new MemoryStream();encoder.Save(ms);return ms.ToArray();
        }
        byte[] bytes=Encode(initial);
        for(int q=initial-4;bytes.Length>budget&&q>=min;q-=4)bytes=Encode(q);
        return bytes; // Never sacrifice legibility merely to hit an arbitrary byte limit.
    }
    private static void WritePdf(string path,IEnumerable<BitmapSource> images,ImageScannerResolution? dpi,int quality){
        using var output=new FileStream(path,FileMode.CreateNew,FileAccess.Write,FileShare.None);
        var offsets=new Dictionary<int,long>();var pages=new List<int>();
        int next=3;
        void Text(string s){var b=Encoding.ASCII.GetBytes(s);output.Write(b,0,b.Length);}
        void Begin(int n){offsets[n]=output.Position;Text(n+" 0 obj\n");}
        void End()=>Text("\nendobj\n");
        string F(double n)=>n.ToString("0.####",CultureInfo.InvariantCulture);
        Text("%PDF-1.4\n");
        foreach(var image in images){
            int page=next++,obj=next++,length=next++,content=next++;pages.Add(page);
            var rgb=new FormatConvertedBitmap(image,PixelFormats.Bgr24,null,0);
            int w=rgb.PixelWidth,h=rgb.PixelHeight,stride=checked(w*3);
            double dx=dpi is ImageScannerResolution rr&&rr.DpiX>0?rr.DpiX:image.DpiX;
            double dy=dpi is ImageScannerResolution ry&&ry.DpiY>0?ry.DpiY:image.DpiY;
            double pw=w*72/Math.Max(1,dx),ph=h*72/Math.Max(1,dy);
            if(!double.IsFinite(pw)||!double.IsFinite(ph)||pw<=0||ph<=0||pw>14400||ph>14400)throw new IOException("Invalid page dimensions.");
            Begin(page);Text($"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 {F(pw)} {F(ph)}] /Resources << /XObject << /Im0 {obj} 0 R >> >> /Contents {content} 0 R >>");End();
            long begin;
            if(quality!=3){
                byte[] jpeg=EncodeDocumentPage(image,quality);
                // Read the encoded dimensions, not the original scan dimensions.
                using var stream=new MemoryStream(jpeg);
                var decoded=BitmapDecoder.Create(stream,BitmapCreateOptions.None,BitmapCacheOption.OnLoad).Frames[0];
                Begin(obj);Text($"<< /Type /XObject /Subtype /Image /Width {decoded.PixelWidth} /Height {decoded.PixelHeight} /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length {length} 0 R >>\nstream\n");
                begin=output.Position;output.Write(jpeg,0,jpeg.Length);
            }else{
                Begin(obj);Text($"<< /Type /XObject /Subtype /Image /Width {w} /Height {h} /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /FlateDecode /Length {length} 0 R >>\nstream\n");
                begin=output.Position;byte[] row=new byte[stride];
                using(var zip=new ZLibStream(output,CompressionLevel.Optimal,true)){
                    for(int y=0;y<h;y++){rgb.CopyPixels(new Int32Rect(0,y,w,1),row,stride,0);for(int x=0;x<stride;x+=3)(row[x],row[x+2])=(row[x+2],row[x]);zip.Write(row,0,stride);}
                }
            }
            long len=output.Position-begin;Text("\nendstream");End();
            Begin(length);Text(len.ToString(CultureInfo.InvariantCulture));End();
            string commands=$"q\n{F(pw)} 0 0 {F(ph)} 0 0 cm\n/Im0 Do\nQ\n";
            Begin(content);Text($"<< /Length {Encoding.ASCII.GetByteCount(commands)} >>\nstream\n"+commands+"endstream");End();
        }
        if(pages.Count==0)throw new IOException("No image pages to write.");
        Begin(1);Text("<< /Type /Catalog /Pages 2 0 R >>");End();
        Begin(2);Text("<< /Type /Pages /Count "+pages.Count+" /Kids ["+string.Join(" ",pages.Select(p=>p+" 0 R"))+"] >>");End();
        long xref=output.Position;Text($"xref\n0 {next}\n0000000000 65535 f \n");
        for(int i=1;i<next;i++)Text(offsets[i].ToString("D10",CultureInfo.InvariantCulture)+" 00000 n \n");
        Text($"trailer\n<< /Size {next} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n");output.Flush(true);
    }
}
