#include <math.h>
#include <stdlib.h>
#include <string.h>
static float bil(const float*m,int n,double x,double y){ if(x<1||y<1||x>n-3||y>n-3) return -1e9; int i=x,j=y; float a=x-i,b=y-j; 
 return (m[j*n+i]*(1-a)+m[j*n+i+1]*a)*(1-b)+(m[(j+1)*n+i]*(1-a)+m[(j+1)*n+i+1]*a)*b;}
// out: W*H*5 floats: height, dist, nx(east), ny(up), nz(north)
void pano(const float*N,int nn,double ncx,double ncy,double nm,const float*F,int fn,double fcx,double fcy,double fm,double hdg,double eye,int W,int H,double e0,double e1,float*out){
 #pragma omp parallel for schedule(dynamic,16)
 for(int u=0;u<W;u++){ double az=((u+0.5)/W-0.5)*2*M_PI; double br=hdg-az; double s=sin(br),c=cos(br); 
  double top=e0; int filled=H; double pd=0,ph=eye-10;
  for(double d=1500;d<110000;){ double nr=nn*nm/2-200; double h; int near=d<nr; 
   if(near) h=bil(N,nn,ncx+d*s/nm,ncy-d*c/nm); else h=bil(F,fn,fcx+d*s/fm,fcy-d*c/fm);
   if(h<-1e8) break; double drop=d*d/(2*6371000.0)*0.87; double e=atan2(h-drop-eye,d);
   if(e>top){ int y1=(int)floor((1-(e-e0)/(e1-e0))*H); if(y1<0)y1=0;
     double st=near?nm:fm; const float*M=near?N:F;int n=near?nn:fn; double px=near?ncx+d*s/nm:fcx+d*s/fm, py=near?ncy-d*c/nm:fcy-d*c/fm;
     double gx=(bil(M,n,px+1,py)-bil(M,n,px-1,py))/(2*st), gy=-(bil(M,n,px,py+1)-bil(M,n,px,py-1))/(2*st);
     double l=1/sqrt(gx*gx+gy*gy+1);
     double ptop=top;
     for(int y=filled-1;y>=y1&&y>=0;y--){ float*o=out+(y*W+u)*5; double ee=e0+(1-(y+0.5)/H)*(e1-e0); double t=(ee-ptop)/(e-ptop+1e-12); if(t<0)t=0; if(t>1)t=1; o[0]=ph+(h-ph)*t; if(ph<-1e3)o[0]=h; o[1]=d; o[2]=-gx*l;o[3]=l;o[4]=-gy*l; }
     if(y1<filled) filled=y1; top=e; }
   ph=h; d+= near? fmax(13,d*0.0012): fmax(60,d*0.0015); }
 }}
