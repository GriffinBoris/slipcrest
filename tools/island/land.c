// Terrain tools: distance, rivers, erosion, talus and dunes on square grids.
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <stdint.h>
static const int DX[8]={1,1,0,-1,-1,-1,0,1}, DY[8]={0,1,1,1,0,-1,-1,-1};
static const float DL[8]={1,1.41421356f,1,1.41421356f,1,1.41421356f,1,1.41421356f};
static void edt1(const float*f,float*d,int*v,float*z,int n){
	int k=0; v[0]=0; z[0]=-1e20f; z[1]=1e20f;
	for(int q=1;q<n;q++){
		float s;
		do{ int r=v[k]; s=((f[q]+(float)q*q)-(f[r]+(float)r*r))/(2.f*(q-r)); }while(s<=z[k]&&--k>=0);
		k++; v[k]=q; z[k]=s; z[k+1]=1e20f;
	}
	k=0; for(int q=0;q<n;q++){ while(z[k+1]<q)k++; d[q]=(float)(q-v[k])*(q-v[k])+f[v[k]]; }
}
// Distance in cells from every point to the nearest cell where mask is set.
void distance(const uint8_t*mask,float*out,int n){
	float*f=malloc(n*4),*d=malloc(n*4),*z=malloc((n+1)*4); int*v=malloc(n*4);
	for(int x=0;x<n;x++){ for(int y=0;y<n;y++)f[y]=mask[y*n+x]?0:1e12f; edt1(f,d,v,z,n); for(int y=0;y<n;y++)out[y*n+x]=d[y]; }
	for(int y=0;y<n;y++){ memcpy(f,out+y*n,n*4); edt1(f,d,v,z,n); for(int x=0;x<n;x++)out[y*n+x]=sqrtf(d[x]); }
	free(f);free(d);free(z);free(v);
}
static uint32_t rs=2463534242u; static float rnd(void){ rs^=rs<<13; rs^=rs>>17; rs^=rs<<5; return rs*2.3283064e-10f; }
typedef struct{float k;int i;}Item;
static Item*heap; static int hn;
static void push(float k,int i){ int c=hn++; while(c){int p=(c-1)/2; if(heap[p].k<=k)break; heap[c]=heap[p]; c=p;} heap[c]=(Item){k,i}; }
static Item pop(void){ Item t=heap[0],l=heap[--hn]; int c=0; for(;;){int a=2*c+1; if(a>=hn)break; if(a+1<hn&&heap[a+1].k<heap[a].k)a++; if(heap[a].k>=l.k)break; heap[c]=heap[a]; c=a;} heap[c]=l; return t; }
// Where the water on every cell goes, in an order that visits the lower cell first.
// fill is the surface of the lakes that would stand there.
static int drain(const float*h,float*fill,int*to,float*len,int*order,int n){
	int N=n*n,m=0; uint8_t*seen=calloc(N,1); heap=malloc(sizeof(Item)*(N+8)); hn=0;
	for(int i=0;i<N;i++){ int x=i%n,y=i/n; to[i]=i; len[i]=1; fill[i]=h[i];
		if(h[i]<=0||x==0||y==0||x==n-1||y==n-1){ seen[i]=1; push(h[i],i);} }
	while(hn){ Item t=pop(); int i=t.i,x=i%n,y=i/n; order[m++]=i;
		for(int d=0;d<8;d++){ int a=x+DX[d],b=y+DY[d]; if(a<0||b<0||a>=n||b>=n)continue; int j=b*n+a; if(seen[j])continue;
			seen[j]=1; to[j]=i; len[j]=DL[d]; fill[j]=h[j]>t.k?h[j]:t.k+1e-4f; push(fill[j],j);} }
	free(heap); free(seen);
	// Prefer a steep way down on open slopes. A little chance keeps gullies off the grid's own directions.
	for(int i=0;i<N;i++){ if(h[i]<=0||fill[i]>h[i]+1e-3f)continue; int x=i%n,y=i/n; float best=0; if(x==0||y==0||x==n-1||y==n-1)continue;
		for(int d=0;d<8;d++){ int j=(y+DY[d])*n+x+DX[d]; float s=(fill[i]-fill[j])/DL[d]*(.55f+.9f*rnd()); if(s>best){best=s;to[i]=j;len[i]=DL[d];} } }
	return m;
}
void rivers(const float*h,const float*rain,float*area,float*fill,int n,float cell){
	int N=n*n; int*to=malloc(N*4),*order=malloc(N*4); float*len=malloc(N*4);
	int m=drain(h,fill,to,len,order,n);
	for(int i=0;i<N;i++)area[i]=rain[i]*cell*cell;
	for(int k=m-1;k>=0;k--){ int i=order[k]; if(to[i]!=i)area[to[i]]+=area[i]; }
	free(to);free(order);free(len);
}
// Rivers cut down in proportion to slope and the square root of what they carry, while the soil
// between them creeps downhill, creep square metres a step. The two together space the valleys.
void erode(float*h,const float*soft,const float*rain,int n,float cell,float dt,int steps,float creep){
	int passes=(int)ceilf(creep/(.2f*cell*cell)); float part=passes?creep/(passes*cell*cell):0;
	int N=n*n; int*to=malloc(N*4),*order=malloc(N*4); float*len=malloc(N*4),*fill=malloc(N*4),*area=malloc(N*4);
	for(int s=0;s<steps;s++){
		int m=drain(h,fill,to,len,order,n);
		for(int i=0;i<N;i++)area[i]=rain[i]*cell*cell;
		for(int k=m-1;k>=0;k--){ int i=order[k]; if(to[i]!=i)area[to[i]]+=area[i]; }
		for(int k=0;k<m;k++){ int i=order[k],j=to[i]; if(i==j||h[i]<=0)continue;
			float low=h[j]>0?h[j]:0; if(h[i]<=low)continue;
			float f=soft[i]*dt*sqrtf(area[i])/(cell*len[i]); h[i]=(h[i]+f*low)/(1+f); }
		for(int p=0;p<passes;p++){ memcpy(fill,h,N*4);
			for(int y=1;y<n-1;y++)for(int x=1;x<n-1;x++){ int i=y*n+x; float v=fill[i],sum=0; if(v<=0)continue;
				for(int k=0;k<8;k+=2){ float u=fill[(y+DY[k])*n+x+DX[k]]; if(u>0)sum+=u-v; }
				h[i]=v+part*sum; } }
	}
	free(to);free(order);free(len);free(fill);free(area);
}
// Loose ground slumps until no slope is steeper than it can hold.
void slump(float*h,const float*hold,int n,float cell,int steps){
	int N=n*n; float*d=malloc(N*4);
	for(int s=0;s<steps;s++){ memset(d,0,N*4);
		for(int y=1;y<n-1;y++)for(int x=1;x<n-1;x++){ int i=y*n+x; float worst=0; int w=0;
			for(int k=0;k<8;k++){ int j=(y+DY[k])*n+x+DX[k]; float over=h[i]-h[j]-hold[i]*cell*DL[k]; if(over>worst){worst=over;w=j;} }
			if(worst>0){ d[i]-=.25f*worst; d[w]+=.25f*worst; } }
		for(int i=0;i<N;i++)h[i]+=d[i]; }
	free(d);
}
// Steep sand passes a quarter of what it cannot hold to the lower cell. The bed is periodic.
static void slide(float*h,float*f,int n,int passes,float cell,float limit){
	static const int SX[4]={0,1,1,-1}, SY[4]={1,0,1,1}; static const float SL[4]={1,1,1.41421356f,1.41421356f};
	for(int s=0;s<passes;s++)for(int k=0;k<4;k++){ float rest=limit*cell*SL[k]; int dx=SX[k];
		#define FLOW(x,w) { float d=above[w]-row[x],over=fabsf(d)-rest; give[x]=over>0?copysignf(.25f*over,d):0; }
		for(int y=0;y<n;y++){ const float*row=h+(size_t)y*n,*above=h+(size_t)((y-SY[k]+n)%n)*n; float*give=f+(size_t)y*n;
			FLOW(0,(n-dx)%n) for(int x=1;x<n-1;x++)FLOW(x,x-dx) FLOW(n-1,(2*n-1-dx)%n) }
		for(int y=0;y<n;y++){ float*row=h+(size_t)y*n; const float*in=f+(size_t)y*n,*out=f+(size_t)((y+SY[k])%n)*n;
			row[0]+=in[0]-out[(dx+n)%n]; for(int x=1;x<n-1;x++)row[x]+=in[x]-out[x+dx]; row[n-1]+=in[n-1]-out[(n-1+dx)%n]; } }
}
void rest(float*h,int n,int passes,float cell,float limit){ float*f=malloc((size_t)n*n*4); slide(h,f,n,passes,cell,limit); free(f); }
// Go one row on with the wind, which drifts sideways by so many cells at every place.
static void across(float*row,float*tmp,int n,const float*sway,float more){
	memcpy(tmp+4,row,n*4); memcpy(tmp,row+n-4,16); memcpy(tmp+4+n,row,16);
	for(int x=0;x<n;x++){ float at=x+4-fminf(fmaxf(sway[x]+more,-2.9f),2.9f); int i=(int)at; row[x]=tmp[i]+(at-i)*(tmp[i+1]-tmp[i]); }
}
// The bed as the wind feels it: behind a crest the air parts from the sand and lands farther on.
void lee(const float*h,int n,const float*sway,float more,float*felt,float cell,float land){
	float*shade=malloc(n*4),*tmp=malloc((n+8)*4); for(int x=0;x<n;x++)shade[x]=-1e3f;
	for(int z=-60;z<n;z++){ size_t at=(size_t)((z+n)%n)*n; const float*row=h+at; across(shade,tmp,n,sway+at,more);
		for(int x=0;x<n;x++)shade[x]=fmaxf(row[x],shade[x]-land*cell); if(z>=0)memcpy(felt+at,shade,n*4); }
	free(shade);free(tmp);
}
// March the wind over the bed, from the first row to the last, once for each turn. It drifts
// sideways by sway cells a row, and more in this turn. load is the sand the wind can carry at
// every place, flux the sand in the air. Within reach metres of a change the air has mostly
// taken up or dropped what it should. land is how fast it comes down behind a crest.
void blow(float*h,int n,const float*sway,const float*more,int turns,const float*load,float*flux,float cell,float reach,float land,float roll){
	float settle=1-expf(-cell/(.6f*reach)),lift=1-expf(-cell/reach); float*f=malloc((size_t)n*n*4),*shade=malloc(n*4),*tmp=malloc((n+8)*4),*side=malloc((n+1)*4);
	for(int t=0;t<turns;t++){
		for(int x=0;x<n;x++)shade[x]=-1e3f;
		for(int z=-60;z<n;z++){ size_t at=(size_t)((z+n)%n)*n; float*row=h+at; const float*full_=load+at; across(shade,tmp,n,sway+at,more[t]);
			if(z<0){ for(int x=0;x<n;x++)shade[x]=fmaxf(row[x],shade[x]-land*cell); continue; }
			across(flux,tmp,n,sway+at,more[t]); memcpy(tmp+1,flux,n*4); tmp[0]=flux[n-1]; tmp[n+1]=flux[0];
			// Grains that hop along a slope also roll down it.
			side[0]=side[n]=fminf(roll*(flux[0]+flux[n-1])/(2*cell*cell),.24f)*(row[0]-row[n-1]);
			for(int x=1;x<n;x++)side[x]=fminf(roll*(flux[x]+flux[x-1])/(2*cell*cell),.24f)*(row[x]-row[x-1]);
			for(int x=0;x<n;x++){ float was=row[x],low=shade[x]-land*cell,air=flux[x]+.2f*(tmp[x]+tmp[x+2]-2*tmp[x+1]),full=was>=low?full_[x]:0;
				float gain=fminf((full-air)*(full<air?settle:lift),was*.5f*cell); flux[x]=air+gain; row[x]=was-gain/cell+side[x+1]-side[x]; shade[x]=fmaxf(was,low); } }
		slide(h,f,n,2,cell,.61f); }
	free(f);free(shade);free(tmp);free(side);
}
// The easiest way for a machine from one cell to another. Climbing costs with the square
// of the grade, so steep hills get switchbacks. fee is the price of the ground itself, never
// below least. The way remembers its heading and turns at most an eighth of a circle with
// every step, so no bend is tighter than about 15 m.
int route(const float*h,const float*fee,int n,float cell,float grade,float least,int from,int to,int*path,int most){
	static const int RX[16]={1,2,1,1,0,-1,-1,-2,-1,-2,-1,-1,0,1,1,2}, RY[16]={0,1,1,2,1,2,1,1,0,-1,-1,-2,-1,-2,-1,-1};
	static const float TURN[3]={0,3,26};
	int N=n*n,S=N*16; float*cost=malloc((size_t)S*4); unsigned char*back=malloc(S); heap=malloc(sizeof(Item)*(size_t)S*2); hn=0;
	for(int i=0;i<S;i++)cost[i]=1e30f;
	int tx=to%n,ty=to/n,goal=-1;
	#define AHEAD(a,b) (cell*least*sqrtf((float)((a)-tx)*((a)-tx)+(float)((b)-ty)*((b)-ty)))
	for(int d=0;d<16;d++){ cost[from*16+d]=0; back[from*16+d]=255; push(AHEAD(from%n,from/n),from*16+d); }
	while(hn){ Item t=pop(); int i=t.i/16,d=t.i&15,x=i%n,y=i/n; float now=cost[t.i]; if(t.k>now+AHEAD(x,y)+.01f)continue; if(i==to){ goal=t.i; break; }
		for(int e=-2;e<=2;e++){ int k=(d+e)&15,a=x+RX[k],b=y+RY[k]; if(a<0||b<0||a>=n||b>=n)continue; int j=b*n+a;
			float l=cell*sqrtf((float)(RX[k]*RX[k]+RY[k]*RY[k])),g=(h[j]-h[i])/l/grade,c=l*(1+g*g*2+fmaxf(0,fabsf(g)-1.6f)*40);
			if(k&1){ int u=(y+RY[k]/2)*n+x+RX[k]/2,v=(y+RY[k]-RY[k]/2)*n+x+RX[k]-RX[k]/2; c+=4*fabsf(.5f*(h[u]+h[v]-h[i]-h[j])); }
			c=now+(c+TURN[abs(e)])*.5f*(fee[i]+fee[j]); int q=j*16+k; if(c<cost[q]&&hn<2*S-8){ cost[q]=c; back[q]=d; push(c+AHEAD(a,b),q); } } }
	int m=0; while(goal>=0&&m<most){ path[m++]=goal/16; int d=goal&15,b=back[goal]; if(b==255)break; goal=(goal/16-RY[d]*n-RX[d])*16+b; }
	free(cost);free(back);free(heap); return m;
}
