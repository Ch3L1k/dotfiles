--!nonstrict
-- Local UI for Noctalia recording and explicit physical monitor capture.
local helper=noctalia.expandPath("~/.local/bin/noctalia-record-control")
local qualities={28,21,16}
local rates={30,60,120}
local sizes={"original","1920x1080","1280x720"}
local audio={"none","default_output","default_input","both"}
local delays={0,3,5}
local prefs={source="portal",quality=21,fps=60,resolution="original",audio="default_output",delay=3,cursor=true}
local info={recording=false,pending=false,available=true,folder=noctalia.expandPath("~/Videos/Recordings")}
local function sourceOptions()
  local values={"portal","region","focused"}
  local options={"Экран или окно…","Область экрана…","Текущий монитор"}
  for _,monitor in ipairs(info.monitors or {}) do
    table.insert(values,monitor.source)
    table.insert(options,monitor.label)
  end
  local ready=true
  if prefs.source:sub(1,8)=="monitor:" and not table.find(values,prefs.source) then
    table.insert(values,prefs.source)
    table.insert(options,"Отключён · "..prefs.source:sub(9))
    ready=false
  end
  return options,values,ready
end
local busy=false
local checking=false
local shown=false
local generation=0
local prefsLoaded=false
local prefsEdited=false
local errorText=""
local ticks=0
local function index(values,value)
  for i,v in ipairs(values) do if v==value then return i-1 end end
  return 0
end
local function active() return info.recording or info.pending end
local function field(label,options,values,key)
  return ui.row({gap=16,align="center"},{
    ui.label({text=label,width=138,color="on_surface_variant",fontSize=14}),
    ui.select({key=key,options=options,selectedIndex=index(values,prefs[key]),flexGrow=1,enabled=prefsLoaded and not active() and not busy,
      onChange=function(value)
        local n=tonumber(value)
        if prefsLoaded and n and values[n+1]~=nil and prefs[key]~=values[n+1] then prefs[key]=values[n+1];prefsEdited=true end
      end}),
  })
end
function render()
  local sourceLabels,sources,sourceReady=sourceOptions()
  local status=info.recording and "Идёт запись" or (info.pending and "Подготовка записи…" or "Готово к записи")
  panel.render(ui.column({padding=24,gap=14,flexGrow=1},{
    ui.row({gap=12,align="center"},{
      ui.glyph({name="video",size=28,color=info.recording and "error" or "primary"}),
      ui.column({gap=3,flexGrow=1},{ui.label({text="Запись экрана",fontSize=24,fontWeight="bold"}),
        ui.label({text="Аппаратная запись · MP4",fontSize=12,color="on_surface_variant"})}),
      ui.button({glyph="x",variant="ghost",onClick=function() panel.close() end}),
    }),
    ui.row({fill=info.recording and "error_container" or "surface_container_high",radius=14,padding=12,gap=8,align="center"},{
      ui.glyph({name=info.recording and "circle-filled" or "circle-check",size=15,color=info.recording and "error" or "primary"}),
      ui.label({text=status,fontSize=14,color=info.recording and "on_error_container" or "on_surface"}),
    }),
    ui.scroll({flexGrow=1,gap=12},{
      field("Что записывать",sourceLabels,sources,"source"),
      field("Качество",{"Хорошее · меньше файл","Высокое","Максимальное"},qualities,"quality"),
      field("Частота кадров",{"30 FPS","60 FPS","120 FPS"},rates,"fps"),
      field("Размер кадра",{"Как на экране","1920 × 1080","1280 × 720"},sizes,"resolution"),
      field("Звук",{"Без звука","Звук компьютера","Микрофон","Компьютер + микрофон"},audio,"audio"),
      field("Задержка",{"Без задержки","3 секунды","5 секунд"},delays,"delay"),
      ui.row({gap=16,align="center"},{ui.label({text="Показывать курсор",flexGrow=1,color="on_surface_variant",fontSize=14}),
        ui.toggle({checked=prefs.cursor,enabled=prefsLoaded and not active() and not busy,onChange=function(value)
          if prefsLoaded and prefs.cursor~=(value=="true") then prefs.cursor=value=="true";prefsEdited=true end
        end})}),
      ui.label({text=errorText~="" and errorText or (info.error or ""),color="error",fontSize=12,maxLines=3,visible=errorText~="" or (info.error or "")~=""}),
    }),
    ui.row({gap=8,align="center"},{
      ui.label({text="Videos / Recordings",fontSize=12,color="on_surface_variant",flexGrow=1}),
      ui.button({text="Папка записей",glyph="folder-open",variant="ghost",controlSize="sm",onClick="openFolder"}),
    }),
    ui.row({gap=10},{
      ui.button({text=active() and "Остановить и сохранить" or (busy and "Подготовка…" or "Начать запись"),
        glyph=active() and "player-stop-filled" or "player-record",variant=active() and "destructive" or "primary",
        flexGrow=1,enabled=prefsLoaded and not busy and info.available and (active() or sourceReady),onClick="record"}),
    }),
  }))
end
local function refresh()
  if checking then return end
  checking=true
  local requested=generation
  noctalia.runAsync({helper,"get"},function(result)
    if requested~=generation then return end
    checking=false
    if result.exitCode==0 then
      local data=noctalia.json.decode(result.stdout)
      if type(data)=="table" then
        info=data
        if not prefsLoaded and type(data.prefs)=="table" then prefs=data.prefs;prefsLoaded=true end
      end
    else errorText=result.stderr end
    if shown then render() end
  end,5000)
end
function record()
  if busy or not prefsLoaded then return end
  local _,_,sourceReady=sourceOptions()
  if not active() and not sourceReady then return end
  busy=true;errorText="";render()
  if active() then
    noctalia.runAsync({helper,"stop"},function(result)
      busy=false
      if result.exitCode~=0 then errorText=result.stderr end
      refresh()
    end,10000)
  else
    local data=noctalia.json.encode(prefs)
    local ok=noctalia.runAsync({"systemd-run","--user","--collect","--quiet","--unit=noctalia-record-start",helper,"start",data},function(result)
      busy=false
      if result.exitCode==0 then prefsEdited=false;panel.close()
      else errorText=result.stderr;render() end
    end,10000)
    if not ok then busy=false;errorText="Не удалось запустить запись";render() end
  end
end
function openFolder() noctalia.runAsync({"xdg-open",info.folder}) end
function advanced()
  panel.close()
  noctalia.runAsync({"noctalia","msg","settings-open-plugin","noctalia/screen_recorder"})
end
function onOpen()
  generation+=1;checking=false;prefsLoaded=false;prefsEdited=false
  shown=true;busy=false;ticks=0
  render();refresh()
  panel.setWantsSecondTicks(true)
end
function onClose()
  shown=false;generation+=1
  if prefsLoaded and prefsEdited then
    noctalia.runAsync({helper,"save",noctalia.json.encode(prefs)})
  end
end
function update()
  if not shown then return end
  ticks+=1
  if ticks%2==0 then refresh() end
end
