"""LostFound API: campus board, owner claims, threaded messages, uploads and JWT auth."""
import base64, hashlib, hmac, json, os, secrets, sqlite3, time
from datetime import datetime
from pathlib import Path
from typing import Optional
from fastapi import FastAPI, Depends, Header, HTTPException, Query, UploadFile, File
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse, JSONResponse
from fastapi.encoders import jsonable_encoder
from pydantic import BaseModel, Field

ROOT=Path(__file__).resolve().parent; DB=Path(os.getenv("DB_PATH",ROOT/"app.db")); UPLOADS=ROOT/"uploads"; UPLOADS.mkdir(exist_ok=True)
SECRET=os.getenv("JWT_SECRET","lostfound-dev-secret-change-before-deploy").encode()
app=FastAPI(title="LostFound API",version="1.0.0",description="Доска находок кампуса, заявки и переписка")
app.add_middleware(CORSMiddleware,allow_origins=["*"],allow_methods=["*"],allow_headers=["*"])
@app.exception_handler(HTTPException)
async def http_error(_,exc): return JSONResponse(status_code=exc.status_code,content={"error":{"code":(exc.headers or {}).get("code","REQUEST_ERROR"),"message":str(exc.detail)}})
@app.exception_handler(RequestValidationError)
async def validation_error(_,exc):return JSONResponse(status_code=422,content=jsonable_encoder({"error":{"code":"VALIDATION_ERROR","message":"Проверьте переданные поля","details":exc.errors()}}))

def db():
 c=sqlite3.connect(DB);c.row_factory=sqlite3.Row
 c.executescript("""CREATE TABLE IF NOT EXISTS users(id INTEGER PRIMARY KEY,name TEXT NOT NULL,email TEXT UNIQUE NOT NULL,salt TEXT NOT NULL,password TEXT NOT NULL);
 CREATE TABLE IF NOT EXISTS items(id INTEGER PRIMARY KEY,userId INTEGER NOT NULL,type TEXT NOT NULL,title TEXT NOT NULL,description TEXT NOT NULL,imageUrl TEXT NOT NULL,location TEXT NOT NULL,date TEXT NOT NULL,status TEXT NOT NULL DEFAULT 'Открыто',createdAt TEXT NOT NULL);
 CREATE TABLE IF NOT EXISTS claims(id INTEGER PRIMARY KEY,itemId INTEGER NOT NULL,userId INTEGER NOT NULL,message TEXT NOT NULL,status TEXT NOT NULL DEFAULT 'Ожидает',createdAt TEXT NOT NULL);
 CREATE TABLE IF NOT EXISTS messages(id INTEGER PRIMARY KEY,claimId INTEGER NOT NULL,senderId INTEGER NOT NULL,text TEXT NOT NULL,sentAt TEXT NOT NULL);""")
 if c.execute("select count(*) from items").fetchone()[0]==0:
  salt=secrets.token_hex(16);ph=hashlib.pbkdf2_hmac("sha256",b"demo123",salt.encode(),180000).hex()
  c.execute("insert or ignore into users(id,name,email,salt,password) values(1,'Дежурный бюро','campus@demo.md',?,?)",(salt,ph))
  today=datetime.now().date().isoformat()
  seed=[("Нашёл","Чёрный кошелёк","Небольшой кошелёк с картами, найден у входа в корпус.","","Корпус 1 · главный вход",today,"Открыто",1),
        ("Потерял","Флешка Kingston","Чёрная флешка на 32 ГБ, возможно, в компьютерной лаборатории.","","Лаборатория 204",today,"Открыто",1),
        ("Нашёл","Зонт в клетку","Зонт оставили после пары.","","Библиотека · 2 этаж",today,"Открыто",1),
        ("Потерял","Синяя папка","Папка с конспектами по базам данных.","","Аудитория 312",today,"Открыто",1),
        ("Нашёл","Наушники в футляре","Белые беспроводные наушники.","","Столовая кампуса",today,"Открыто",1)]
  c.executemany("insert into items(type,title,description,imageUrl,location,date,status,userId,createdAt) values(?,?,?,?,?,?,?,?,?)",[(a,b,d,i,l,dt,st,uid,datetime.now().astimezone().isoformat()) for a,b,d,i,l,dt,st,uid in seed]);c.commit()
 return c
def make_token(uid):
 head=base64.urlsafe_b64encode(b'{"alg":"HS256","typ":"JWT"}').decode().rstrip("=")
 p=base64.urlsafe_b64encode(json.dumps({"sub":uid,"iat":int(time.time()),"exp":int(time.time())+604800}).encode()).decode().rstrip("=")
 signing=head+"."+p;sig=base64.urlsafe_b64encode(hmac.new(SECRET,signing.encode(),hashlib.sha256).digest()).decode().rstrip("=")
 return signing+"."+sig
def current_user(authorization:Optional[str]=Header(None)):
 try:
  kind,t=authorization.split(" ",1);head,p,s=t.split(".",2);signing=head+"."+p;expected=base64.urlsafe_b64encode(hmac.new(SECRET,signing.encode(),hashlib.sha256).digest()).decode().rstrip("=");header=json.loads(base64.urlsafe_b64decode(head+"="*(-len(head)%4)));data=json.loads(base64.urlsafe_b64decode(p+"="*(-len(p)%4)))
  if kind.lower()!="bearer" or header.get("alg")!="HS256" or not hmac.compare_digest(s,expected) or data["exp"]<time.time():raise ValueError()
  return int(data["sub"])
 except Exception:raise HTTPException(401,"Требуется действующий Bearer token",headers={"code":"UNAUTHORIZED"})
def user_json(r):return {"id":r["id"],"name":r["name"],"email":r["email"]}
def item_json(r):return {k:r[k] for k in ("id","userId","type","title","description","imageUrl","location","date","status","createdAt")}
def claim_json(r):return {"id":r["id"],"itemId":r["itemId"],"userId":r["userId"],"ownerId":r["ownerId"],"message":r["message"],"status":r["status"],"itemTitle":r["itemTitle"],"createdAt":r["createdAt"]}
def message_json(r):return {k:r[k] for k in ("id","claimId","senderId","text","sentAt")}
def paged(rows,total,page,limit):return {"items":[dict(r) for r in rows],"page":page,"limit":limit,"total":total,"pages":(total+limit-1)//limit}

class Register(BaseModel):name:str=Field(min_length=1,max_length=80);email:str;password:str=Field(min_length=6,max_length=128)
class Login(BaseModel):email:str;password:str
class ItemCreate(BaseModel):
 type:str;title:str=Field(min_length=1,max_length=140);description:str="";imageUrl:str="";location:str=Field(min_length=1,max_length=180);date:str=""
class ItemPatch(BaseModel):
 type:Optional[str]=None;title:Optional[str]=None;description:Optional[str]=None;imageUrl:Optional[str]=None;location:Optional[str]=None;date:Optional[str]=None;status:Optional[str]=None
class ClaimCreate(BaseModel):itemId:int;message:str=Field(min_length=10,max_length=2000)
class ClaimPatch(BaseModel):status:str
class MessageCreate(BaseModel):claimId:int;text:str=Field(min_length=1,max_length=2000)

@app.get("/health")
def health():return {"status":"ok"}
@app.post("/auth/register")
def register(body:Register):
 c=db();salt=secrets.token_hex(16);ph=hashlib.pbkdf2_hmac("sha256",body.password.encode(),salt.encode(),180000).hex()
 try:cur=c.execute("insert into users(name,email,salt,password) values(?,?,?,?)",(body.name.strip(),body.email.lower().strip(),salt,ph));c.commit()
 except sqlite3.IntegrityError:raise HTTPException(409,"Email уже зарегистрирован",headers={"code":"CONFLICT"})
 u=c.execute("select * from users where id=?",(cur.lastrowid,)).fetchone();return {"token":make_token(u["id"]),"user":user_json(u)}
@app.post("/auth/login")
def login(body:Login):
 c=db();u=c.execute("select * from users where email=?",(body.email.lower().strip(),)).fetchone()
 if not u or not hmac.compare_digest(u["password"],hashlib.pbkdf2_hmac("sha256",body.password.encode(),u["salt"].encode(),180000).hex()):raise HTTPException(401,"Неверный email или пароль",headers={"code":"UNAUTHORIZED"})
 return {"token":make_token(u["id"]),"user":user_json(u)}
@app.get("/auth/me")
def me(uid:int=Depends(current_user)):return user_json(db().execute("select * from users where id=?",(uid,)).fetchone())

@app.get("/items/mine")
def my_items(uid:int=Depends(current_user)):
 rows=db().execute("select * from items where userId=? order by id desc",(uid,)).fetchall();return paged([item_json(r) for r in rows],len(rows),1,max(len(rows),1))
@app.get("/items")
def list_items(type:str="",search:str="",location:str="",page:int=Query(1,ge=1),limit:int=Query(20,ge=1,le=100),uid:int=Depends(current_user)):
 where="where status!='Возвращено'";args=[]
 if type:where+=" and type=?";args.append(type)
 if search:where+=" and (title like ? or description like ?)";args.extend([f"%{search}%",f"%{search}%"])
 if location:where+=" and location like ?";args.append(f"%{location}%")
 c=db();total=c.execute(f"select count(*) from items {where}",args).fetchone()[0];rows=c.execute(f"select * from items {where} order by id desc limit ? offset ?",args+[limit,(page-1)*limit]).fetchall()
 return {"items":[item_json(r) for r in rows],"page":page,"limit":limit,"total":total,"pages":(total+limit-1)//limit}
@app.get("/items/{iid}")
def get_item(iid:int,uid:int=Depends(current_user)):
 r=db().execute("select * from items where id=?",(iid,)).fetchone()
 if not r:raise HTTPException(404,"Объявление не найдено",headers={"code":"NOT_FOUND"})
 return item_json(r)
@app.post("/items")
def create_item(body:ItemCreate,uid:int=Depends(current_user)):
 if body.type not in ("Потерял","Нашёл"):raise HTTPException(422,"Тип должен быть «Потерял» или «Нашёл»",headers={"code":"VALIDATION_ERROR"})
 c=db();cur=c.execute("insert into items(userId,type,title,description,imageUrl,location,date,status,createdAt) values(?,?,?,?,?,?,?,'Открыто',?)",(uid,body.type,body.title.strip(),body.description,body.imageUrl,body.location.strip(),body.date or datetime.now().date().isoformat(),datetime.now().astimezone().isoformat(timespec="seconds")));c.commit()
 return item_json(c.execute("select * from items where id=?",(cur.lastrowid,)).fetchone())
@app.put("/items/{iid}")
def update_item(iid:int,body:ItemPatch,uid:int=Depends(current_user)):
 c=db();r=c.execute("select * from items where id=?",(iid,)).fetchone()
 if not r:raise HTTPException(404,"Объявление не найдено",headers={"code":"NOT_FOUND"})
 if r["userId"]!=uid:raise HTTPException(403,"Изменять объявление может только автор",headers={"code":"FORBIDDEN"})
 vals=body.model_dump(exclude_unset=True)
 if "status" in vals and vals["status"] not in ("Открыто","Возвращено"):raise HTTPException(422,"Недопустимый статус",headers={"code":"VALIDATION_ERROR"})
 if vals:
  sql=", ".join(f"{k}=?" for k in vals);c.execute(f"update items set {sql} where id=?",[*vals.values(),iid]);c.commit()
 return item_json(c.execute("select * from items where id=?",(iid,)).fetchone())
@app.delete("/items/{iid}")
def delete_item(iid:int,uid:int=Depends(current_user)):
 c=db();r=c.execute("select userId from items where id=?",(iid,)).fetchone()
 if not r:raise HTTPException(404,"Объявление не найдено",headers={"code":"NOT_FOUND"})
 if r["userId"]!=uid:raise HTTPException(403,"Удалять объявление может только автор",headers={"code":"FORBIDDEN"})
 c.execute("delete from messages where claimId in (select id from claims where itemId=?)",(iid,));c.execute("delete from claims where itemId=?",(iid,));c.execute("delete from items where id=?",(iid,));c.commit();return {"deleted":True}

def claim_access(c,cid,uid):
 r=c.execute("select claims.*,items.userId as ownerId,items.title as itemTitle from claims join items on items.id=claims.itemId where claims.id=?",(cid,)).fetchone()
 if not r:raise HTTPException(404,"Заявка не найдена",headers={"code":"NOT_FOUND"})
 if uid not in (r["ownerId"],r["userId"]):raise HTTPException(403,"Нет доступа к этой заявке",headers={"code":"FORBIDDEN"})
 return r
@app.get("/claims/mine")
def my_claims(uid:int=Depends(current_user)):
 c=db();rows=c.execute("select claims.*,items.userId as ownerId,items.title as itemTitle from claims join items on items.id=claims.itemId where claims.userId=? or items.userId=? order by claims.id desc",(uid,uid)).fetchall()
 data=[claim_json(r) for r in rows];return {"items":data,"page":1,"limit":max(1,len(data)),"total":len(data),"pages":1}
@app.get("/claims")
def list_claims(itemId:Optional[int]=None,page:int=Query(1,ge=1),limit:int=Query(20,ge=1,le=100),uid:int=Depends(current_user)):
 c=db();base="from claims join items on items.id=claims.itemId where (claims.userId=? or items.userId=?)";args=[uid,uid]
 if itemId is not None:base+=" and claims.itemId=?";args.append(itemId)
 total=c.execute("select count(*) "+base,args).fetchone()[0];rows=c.execute("select claims.*,items.userId as ownerId,items.title as itemTitle "+base+" order by claims.id desc limit ? offset ?",args+[limit,(page-1)*limit]).fetchall()
 return {"items":[claim_json(r) for r in rows],"page":page,"limit":limit,"total":total,"pages":(total+limit-1)//limit}
@app.post("/claims")
def create_claim(body:ClaimCreate,uid:int=Depends(current_user)):
 c=db();item=c.execute("select * from items where id=?",(body.itemId,)).fetchone()
 if not item or item["status"]!="Открыто":raise HTTPException(404,"Открытое объявление не найдено",headers={"code":"NOT_FOUND"})
 if item["userId"]==uid:raise HTTPException(409,"Нельзя подать заявку на собственное объявление",headers={"code":"CONFLICT"})
 cur=c.execute("insert into claims(itemId,userId,message,status,createdAt) values(?,?,?,'Ожидает',?)",(body.itemId,uid,body.message.strip(),datetime.now().astimezone().isoformat(timespec="seconds")))
 c.execute("insert into messages(claimId,senderId,text,sentAt) values(?,?,?,?)",(cur.lastrowid,uid,body.message.strip(),datetime.now().astimezone().isoformat(timespec="seconds")));c.commit()
 r=c.execute("select claims.*,items.userId as ownerId,items.title as itemTitle from claims join items on items.id=claims.itemId where claims.id=?",(cur.lastrowid,)).fetchone();return claim_json(r)
@app.put("/claims/{cid}")
def update_claim(cid:int,body:ClaimPatch,uid:int=Depends(current_user)):
 c=db();r=claim_access(c,cid,uid)
 if uid!=r["ownerId"]:raise HTTPException(403,"Решение по заявке принимает автор объявления",headers={"code":"FORBIDDEN"})
 if body.status not in ("Принята","Отклонена"):raise HTTPException(422,"Выберите «Принята» или «Отклонена»",headers={"code":"VALIDATION_ERROR"})
 c.execute("update claims set status=? where id=?",(body.status,cid))
 if body.status=="Принята":c.execute("update items set status='Возвращено' where id=?",(r["itemId"],))
 c.commit();return {"id":cid,"status":body.status}
@app.delete("/claims/{cid}")
def delete_claim(cid:int,uid:int=Depends(current_user)):
 c=db();r=claim_access(c,cid,uid);c.execute("delete from messages where claimId=?",(cid,));c.execute("delete from claims where id=?",(cid,));c.commit();return {"deleted":True}

@app.get("/messages")
def list_messages(claimId:int,page:int=Query(1,ge=1),limit:int=Query(50,ge=1,le=100),uid:int=Depends(current_user)):
 c=db();claim_access(c,claimId,uid);total=c.execute("select count(*) from messages where claimId=?",(claimId,)).fetchone()[0];rows=c.execute("select * from messages where claimId=? order by id limit ? offset ?",(claimId,limit,(page-1)*limit)).fetchall()
 return {"items":[message_json(r) for r in rows],"page":page,"limit":limit,"total":total,"pages":(total+limit-1)//limit}
@app.post("/messages")
def create_message(body:MessageCreate,uid:int=Depends(current_user)):
 c=db();claim_access(c,body.claimId,uid);cur=c.execute("insert into messages(claimId,senderId,text,sentAt) values(?,?,?,?)",(body.claimId,uid,body.text.strip(),datetime.now().astimezone().isoformat(timespec="seconds")));c.commit()
 return message_json(c.execute("select * from messages where id=?",(cur.lastrowid,)).fetchone())
@app.delete("/messages/{mid}")
def delete_message(mid:int,uid:int=Depends(current_user)):
 c=db();r=c.execute("select * from messages where id=?",(mid,)).fetchone()
 if not r:raise HTTPException(404,"Сообщение не найдено",headers={"code":"NOT_FOUND"})
 claim_access(c,r["claimId"],uid)
 if r["senderId"]!=uid:raise HTTPException(403,"Удалить сообщение может только автор",headers={"code":"FORBIDDEN"})
 c.execute("delete from messages where id=?",(mid,));c.commit();return {"deleted":True}

@app.post("/files")
async def upload(file:UploadFile=File(...),uid:int=Depends(current_user)):
 data=await file.read(5*1024*1024+1)
 if len(data)>5*1024*1024:raise HTTPException(413,"Размер файла превышает 5 МБ",headers={"code":"VALIDATION_ERROR"})
 name=secrets.token_hex(16)+Path(file.filename or "").suffix[:12];(UPLOADS/name).write_bytes(data);return {"id":name,"url":f"/files/{name}"}
@app.get("/files/{name}")
def download(name:str):
 path=(UPLOADS/name).resolve()
 if path.parent!=UPLOADS.resolve() or not path.is_file():raise HTTPException(404,"Файл не найден",headers={"code":"NOT_FOUND"})
 return FileResponse(path,filename=name,content_disposition_type="attachment",headers={"Content-Security-Policy":"default-src 'none'; sandbox"})
@app.on_event("startup")
def init():db().close()

