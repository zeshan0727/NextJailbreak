/* Read-only installed application inventory for Next Phone Link. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>
#include <fcntl.h>
#include <io.h>
#include <libimobiledevice/libimobiledevice.h>
#include <libimobiledevice/installation_proxy.h>
#include <libimobiledevice/sbservices.h>
#include <plist/plist.h>
int main(int argc,char **argv){
    if(argc==2 && !strcmp(argv[1],"--version")){puts("Next Phone Link inventory helper 1");return 0;}
    if(argc!=2 || strlen(argv[1])<20 || strlen(argv[1])>64){fputs("Expected USB UDID\n",stderr);return 2;}
    for(const char *p=argv[1];*p;p++)if(!isxdigit((unsigned char)*p)&&*p!='-'){fputs("Invalid UDID\n",stderr);return 2;}
    idevice_t device=NULL;instproxy_client_t client=NULL;sbservices_client_t sb=NULL;plist_t opts=NULL,apps=NULL;char *xml=NULL;uint32_t length=0;int result=1;
    idevice_error_t d=idevice_new_with_options(&device,argv[1],IDEVICE_LOOKUP_USBMUX);
    if(d!=IDEVICE_E_SUCCESS){fprintf(stderr,"USB connection failed (%d)\n",(int)d);goto done;}
    instproxy_error_t e=instproxy_client_start_service(device,&client,"NextPhoneLinkInventory");
    if(e!=INSTPROXY_E_SUCCESS){fprintf(stderr,"Unlock the iPhone and trust this computer; installation proxy unavailable (%d)\n",(int)e);goto done;}
    opts=instproxy_client_options_new();
    if(!opts)goto done;
    instproxy_client_options_add(opts,"ApplicationType","Any",NULL);
    instproxy_client_options_set_return_attributes(opts,"CFBundleIdentifier","CFBundleDisplayName","CFBundleName","CFBundleShortVersionString","CFBundleVersion","ApplicationType",NULL);
    e=instproxy_browse(client,opts,&apps);
    if(e!=INSTPROXY_E_SUCCESS||!apps){fprintf(stderr,"Read-only app browse failed (%d)\n",(int)e);goto done;}
    /* Icons come from the same explicitly selected, trusted USB device. */
    if(sbservices_client_start_service(device,&sb,"NextPhoneLinkIcons")==SBSERVICES_E_SUCCESS){
        uint32_t count=plist_array_get_size(apps);
        for(uint32_t i=0;i<count && i<600;i++){
            plist_t app=plist_array_get_item(apps,i);
            plist_t node=plist_dict_get_item(app,"CFBundleIdentifier");
            char *id=NULL,*png=NULL;uint64_t size=0;
            if(node && plist_get_node_type(node)==PLIST_STRING)plist_get_string_val(node,&id);
            if(id && sbservices_get_icon_pngdata(sb,id,&png,&size)==SBSERVICES_E_SUCCESS && png && size>0 && size<=524288){
                plist_dict_set_item(app,"NPLIconPNG",plist_new_data(png,size));
            }
            free(id);free(png);
        }
    }
    plist_to_xml(apps,&xml,&length);
    if(!xml||!length){fputs("No inventory response\n",stderr);goto done;}
    _setmode(_fileno(stdout),_O_BINARY);
    result=fwrite(xml,1,length,stdout)==length?0:1;
done:
    if(xml)plist_mem_free(xml);
    if(apps)plist_free(apps);
    if(opts)instproxy_client_options_free(opts);
    if(sb)sbservices_client_free(sb);
    if(client)instproxy_client_free(client);
    if(device)idevice_free(device);
    return result;
}
