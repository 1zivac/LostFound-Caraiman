from fastapi.testclient import TestClient
import app as api

def make_client(tmp_path,monkeypatch):
    monkeypatch.setattr(api,"DB",tmp_path/"lostfound-test.db")
    api.init()
    return TestClient(api.app)

def test_claim_chat_and_return_flow(tmp_path,monkeypatch):
    c=make_client(tmp_path,monkeypatch)
    r=c.post("/auth/register",json={"name":"Maxim","email":"maxim@example.test","password":"safe-pass-123"})
    h={"Authorization":"Bearer "+r.json()["token"]}
    board=c.get("/items",headers=h).json()["items"]
    found=next(x for x in board if x["type"]=="Нашёл")
    claim=c.post("/claims",headers=h,json={"itemId":found["id"],"message":"На вещи есть синяя наклейка сбоку."})
    assert claim.status_code==200
    cid=claim.json()["id"]
    assert c.get("/messages",headers=h,params={"claimId":cid}).json()["total"]==1
    msg=c.post("/messages",headers=h,json={"claimId":cid,"text":"Могу подойти после пары."})
    assert msg.status_code==200
    assert c.get("/messages",headers=h,params={"claimId":cid}).json()["total"]==2

def test_item_form_errors_are_standardized(tmp_path,monkeypatch):
    c=make_client(tmp_path,monkeypatch)
    token=c.post("/auth/register",json={"name":"Maxim","email":"m2@example.test","password":"safe-pass-123"}).json()["token"]
    r=c.post("/items",headers={"Authorization":"Bearer "+token},json={"type":"Нашёл","title":"","location":"Корпус"})
    assert r.status_code==422
    assert r.json()["error"]["code"]=="VALIDATION_ERROR"
