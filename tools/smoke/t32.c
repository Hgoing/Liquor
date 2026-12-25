#include <windows.h>
#include <stdio.h>
typedef HRESULT (WINAPI *create_t)(void*,int,HMODULE,UINT,const void*,UINT,UINT,void**,void*,void**);
int main(void){
  HMODULE m=LoadLibraryA("d3d11.dll"); char p[MAX_PATH]=""; GetModuleFileNameA(m,p,MAX_PATH);
  create_t c=(create_t)GetProcAddress(m,"D3D11CreateDevice"); void*dev=0; HRESULT hr=c?c(0,1,0,0,0,0,7,&dev,0,0):E_FAIL;
  printf("d3d11 %s device %08lx\n",p,hr);
  HDC dc=GetDC(0); int ok=0;
  for(int i=0;i<600;i++){ HFONT f=CreateFontW(8+i%60,0,0,0,100+(i%9)*100,i&1,0,0,DEFAULT_CHARSET,0,0,0,0,(i%3)?L"Arial":L"MS Gothic"); HGDIOBJ o=SelectObject(dc,f); SIZE s; if(GetTextExtentPoint32W(dc,L"가あA",3,&s)&&s.cx>0) ok++; SelectObject(dc,o);}
  printf("FONTS %d/600\n",ok); return 0;}
