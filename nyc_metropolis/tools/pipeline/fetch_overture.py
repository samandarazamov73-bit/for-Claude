import sys,os,pyarrow.parquet as pq,pyarrow.dataset as ds,pyarrow.compute as pc,pyarrow.fs as fs,time
theme,typ,out=sys.argv[1:4]
x0,y0,x1,y1=map(float,sys.argv[4:8])
f=fs.S3FileSystem(anonymous=True,region='us-west-2',proxy_options=os.environ['HTTPS_PROXY'],tls_ca_file_path='/root/.ccr/ca-bundle.crt')
t=time.time()
d=ds.dataset(f'overturemaps-us-west-2/release/2026-12-16.0/theme={theme}/type={typ}/',filesystem=f,format='parquet')
b=lambda k:pc.field('bbox',k)
flt=(b('xmin')<x1)&(b('xmax')>x0)&(b('ymin')<y1)&(b('ymax')>y0)
tb=d.to_table(filter=flt)
pq.write_table(tb,out); print(typ,tb.num_rows,round(time.time()-t),'s')
