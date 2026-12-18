import re
import subprocess
import time
from pathlib import Path
from xml.etree import ElementTree as ET

def adb(*args):
    return subprocess.check_output(['adb', *args],timeout=30)

def snapshot(name):
    time.sleep(2)
    Path('shots',name+'.png').write_bytes(adb('exec-out','screencap','-p'))
    adb('shell','uiautomator','dump','/sdcard/ui.xml')
    doc=ET.fromstring(adb('exec-out','cat','/sdcard/ui.xml'))
    return {n.get('text'):n.get('bounds') for n in doc.iter('node') if n.get('text')}

def tap(screen,keyword):
    box=next((v for k,v in screen.items() if keyword in k),None)
    assert box,(keyword,screen)
    x,y,r,b=map(int,re.findall(r'\d+',box))
    adb('shell','input','tap',str((x+r)//2),str((y+b)//2))

home=snapshot('Home')
tap(home,'Игроки')
players=snapshot('Players')
tap(players,'Добавить игрока')
time.sleep(1)
adb('shell','input','text','Alex')
dialog=snapshot('Edit')
tap(dialog,next(s for s in dialog if s.lower()=='выбрать'))
time.sleep(1)
adb('shell','am','force-stop','dev.obsidianx.mobile')
adb('shell','am','start','-W','-n','dev.obsidianx.mobile/.Home')
home=snapshot('Active')
assert any('Alex' in t for t in home)
tap(home,'Стиль')
tap(snapshot('Style'),'Затмение')
tap(snapshot('Eclipse'),'Версии')
tap(snapshot('Versions'),'Выбрать релиз')
tap(snapshot('Catalog'),'1.20.1')
time.sleep(6)
result=snapshot('Instance')
print(list(result))
assert any('Java 17' in t for t in result)

tap(result,'Скачать клиент')
for _ in range(12):
    client=snapshot('Client')
    if any('Клиент загружен' in t for t in client): break
else: raise AssertionError(client)
tap(client,'Проверить клиент')
cache=snapshot('Cache')
assert any('Кэш проверен' in t for t in cache),cache
