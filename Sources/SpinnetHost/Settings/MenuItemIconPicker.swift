import AppKit

/// The raw values are the groups' names in LucideIcons.deflate.
enum MenuItemIconGroup: String, CaseIterable {
    case essentials, files, text, media, communication, web, development, devices, time, people, shapes, objects

    var title: String {
        switch self {
        case .essentials: return localized("Essentials")
        case .files: return localized("Files & Documents")
        case .text: return localized("Text & Editing")
        case .media: return localized("Media")
        case .communication: return localized("Communication")
        case .web: return localized("Web & Sharing")
        case .development: return localized("Development Icons")
        case .devices: return localized("Devices")
        case .time: return localized("Time & Weather")
        case .people: return localized("People & Places")
        case .shapes: return localized("Shapes & Arrows")
        case .objects: return localized("Objects")
        }
    }
}

/// Finds the icons a query names, best match first: the name itself, a name
/// that starts with it, a name that holds it, then an icon described by it.
struct MenuItemIconQuery {
    private let words: [String]

    init(_ text: String) {
        words = text.lowercased().split { " .-_".contains($0) }.map(String.init)
    }

    var isEmpty: Bool { words.isEmpty }

    func rank(name: String, words described: String) -> Int? {
        guard let first = words.first else { return 0 }
        let parts = name.split { ".-".contains($0) }
        if parts.elementsEqual(words, by: ==) { return 0 }
        var rank = name.hasPrefix(first) ? 1 : 2
        let described = described.split { ", ".contains($0) }
        for word in words where !name.contains(word) {
            // What an icon shows comes first among its words, what it may stand for later.
            guard let place = described.firstIndex(where: { $0.hasPrefix(word) }) else { return nil }
            rank = max(rank, 3 + place)
        }
        return rank
    }

    func matches<Item>(in items: [Item], name: (Item) -> String, words: (Item) -> String) -> [Item] {
        guard !isEmpty else { return items }
        return items.enumerated().compactMap { index, item in
            rank(name: name(item), words: words(item)).map { (rank: $0, index: index, item: item) }
        }.sorted { ($0.rank, $0.index) < ($1.rank, $1.index) }.map(\.item)
    }
}

enum MenuItemIconPicker {
    struct Symbol {
        let name: String
        let words: String
        let group: MenuItemIconGroup
    }

    /// The offered symbols that match, before them any other symbol of this
    /// macOS that the query names in full.
    static func symbols(matching query: String, in group: MenuItemIconGroup? = nil) -> [Symbol] {
        let offered = MenuItemIconQuery(query).matches(in: offered(in: group),
                                                       name: \.name, words: \.words)
        let name = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !name.isEmpty, !offered.contains(where: { $0.name == name }), isDrawable(name) else { return offered }
        return [Symbol(name: name, words: "", group: group ?? .objects)] + offered
    }

    static func offered(in group: MenuItemIconGroup?) -> [Symbol] {
        guard group == .essentials else { return catalog.filter { group == nil || $0.group == group } }
        let byName = Dictionary(uniqueKeysWithValues: catalog.map { ($0.name, $0) })
        return essentialSymbols.compactMap { byName[$0] }
    }

    static func isDrawable(_ name: String) -> Bool { PackagePictures.hasSymbol(name) }

    /// Leaves out the symbols that Apple allows only for its own products and
    /// features, and those this macOS does not have.
    static let catalog: [Symbol] = MenuItemIconGroup.allCases.flatMap { group in
        (names[group] ?? "").split(whereSeparator: \.isWhitespace).compactMap { entry in
            let parts = entry.split(separator: "=", maxSplits: 1)
            let symbol = parts[0].split(separator: "@")
            let name = String(symbol[0])
            guard symbol.count == 1 || isSystem(atLeast: symbol[1]) else { return nil }
            return Symbol(name: name, words: parts.count > 1 ? String(parts[1]) : "", group: group)
        }
    }

    private static func isSystem(atLeast version: Substring) -> Bool {
        let parts = version.split(separator: ".").compactMap { Int($0) }
        return ProcessInfo.processInfo.isOperatingSystemAtLeast(
            OperatingSystemVersion(majorVersion: parts[0], minorVersion: parts.count > 1 ? parts[1] : 0, patchVersion: 0))
    }

    /// Shown first, each icon in its own group as well.
    static let essentialSymbols = """
        star heart bolt sparkles bell bookmark tag flag magnifyingglass gearshape house person folder doc doc.text doc.on.doc \
        clipboard note.text tray archivebox trash paperclip book newspaper globe link square.and.arrow.up square.and.arrow.down \
        arrow.up.right.square cloud wifi qrcode envelope paperplane bubble.left bubble.left.and.bubble.right phone megaphone \
        hand.thumbsup face.smiling play pause forward.end music.note mic speaker.wave.2 speaker.slash headphones camera \
        camera.viewfinder photo film paintpalette square.and.pencil pencil textformat list.bullet checklist scissors eyedropper \
        arrow.uturn.backward character.bubble macwindow macwindow.on.rectangle rectangle.split.2x1 sidebar.left square.grid.2x2 \
        arrow.up.left.and.arrow.down.right terminal chevron.left.forwardslash.chevron.right curlybraces ladybug \
        arrow.triangle.branch server.rack cylinder.split.1x2 shippingbox puzzlepiece.extension hammer wrench.and.screwdriver command \
        desktopcomputer laptopcomputer keyboard computermouse printer cpu externaldrive battery.100 power gamecontroller lightbulb \
        clock alarm timer calendar hourglass sun.max moon cloud.sun umbrella map mappin.and.ellipse location airplane car building.2 \
        bed.double lock key shield eye slider.horizontal.3 chart.bar creditcard cart gift briefcase graduationcap cup.and.saucer \
        fork.knife leaf flame plus checkmark xmark arrow.clockwise questionmark.circle info.circle exclamationmark.triangle
        """.split(whereSeparator: \.isWhitespace).map(String.init)
    static let essentialLucideIcons = """
        star heart zap sparkles bell bookmark tag flag search settings house user folder file file-text copy clipboard sticky-note \
        inbox archive trash paperclip book-open newspaper globe link share upload download external-link cloud wifi qr-code mail \
        send message-circle messages-square phone megaphone thumbs-up face-slightly-smiling play pause skip-forward eighth-notes mic \
        volume-2 volume-off headphones camera scan image film palette square-pen pencil type list list-checks scissors pipette \
        undo-2 languages app-window picture-in-picture-2 columns-2 panel-left layout-grid maximize-2 terminal code braces bug \
        git-branch server database package puzzle hammer wrench command monitor laptop smartphone keyboard mouse printer cpu \
        hard-drive battery power gamepad-2 lightbulb clock alarm-clock timer calendar hourglass sun moon cloud-sun umbrella map \
        map-pin navigation plane car building bed-double lock key shield eye sliders-horizontal chart-column credit-card \
        shopping-cart gift briefcase graduation-cap coffee utensils leaf flame plus check x refresh-cw circle-question-mark info \
        triangle-exclamation-point
        """.split(whereSeparator: \.isWhitespace).map(String.init)

    /// Each entry is a symbol, after "@" the macOS it came with if that is
    /// later than 13.0, since asking AppKit for every one keeps some 60 MB, and after "=" words that also find it.
    private static let names: [MenuItemIconGroup: String] = [
        .files: """
        bookmark=save bookmark.fill=save tag=label,price tag.fill=label,price archivebox.circle folder=directory \
        folder.fill=directory folder.badge.plus=new folder.badge.gearshape=smart folder.circle questionmark.folder doc=file,page \
        doc.fill=file,page doc.text=file,page,note doc.text.fill=file,page,note doc.richtext=file,page doc.plaintext=file,page \
        doc.on.doc=copy,duplicate doc.on.doc.fill=copy,duplicate doc.on.clipboard=paste doc.badge.plus=new,file \
        doc.badge.gearshape=file,settings doc.text.magnifyingglass=search,file doc.text.image=file doc.viewfinder=scan,ocr \
        doc.append=file doc.zipper=archive,compress clipboard=paste clipboard.fill=paste list.clipboard=tasks,paste \
        list.bullet.clipboard=tasks,paste note.text=memo note=memo note.text.badge.plus=memo,new text.book.closed=notebook,read \
        book=read book.fill=read book.closed=read book.closed.fill=read books.vertical=library,read books.vertical.fill=library,read \
        character.book.closed=dictionary magazine=read newspaper=news,read newspaper.fill=news,read archivebox=storage \
        archivebox.fill=storage tray=inbox tray.fill=inbox tray.2=inbox tray.full=inbox tray.and.arrow.down=save,download \
        tray.and.arrow.up=upload trash=delete,remove trash.fill=delete,remove trash.circle=delete,remove externaldrive=disk,storage \
        externaldrive.fill=disk,storage internaldrive=disk,storage opticaldiscdrive=disk paperclip=attach paperclip.circle=attach \
        square.and.arrow.down=save,download square.and.arrow.down.on.square=save,download rectangle.stack=collection \
        square.stack=collection square.stack.3d.up=layers square.3.layers.3d=layers cabinet=storage,archive shippingbox=package,box \
        shippingbox.fill=package,box signature=sign menucard=menu tablecells=spreadsheet,table tablecells.fill=spreadsheet,table \
        rectangle.and.paperclip=attach list.bullet.rectangle=form list.bullet.rectangle.portrait=form \
        checkmark.rectangle.stack@14.0=tasks lock.doc=private,file arrow.up.doc=upload,file arrow.down.doc=download,file \
        book.pages@14.0=read bookmark.square=save
        """,
        .text: """
        scissors=cut textformat=font,type textformat.size=font,type textformat.size.larger=font textformat.size.smaller=font \
        textformat.abc=letters textformat.123=numbers textformat.alt=font bold italic underline strikethrough character=letter,font \
        character.cursor.ibeam=type,rename text.cursor=type,insert cursorarrow.and.square.on.square.dashed=select \
        character.textbox=rename,type text.alignleft=align,paragraph text.aligncenter=align,paragraph \
        text.alignright=align,paragraph text.justify=align,paragraph text.justify.left=align,paragraph list.bullet list.number \
        list.dash list.star list.triangle list.bullet.indent=outline checklist=tasks,todo checklist.checked=tasks,todo \
        increase.indent decrease.indent paragraphsign text.quote=quote quote.opening=quote quote.closing=quote \
        text.magnifyingglass=search text.viewfinder=scan,ocr text.append text.insert text.badge.checkmark=spelling \
        text.badge.plus=add text.badge.star text.word.spacing text.line.first.and.arrowtriangle.forward text.below.photo=caption \
        text.redaction pencil=edit,write pencil.circle=edit,write pencil.line=edit,write pencil.and.outline=edit,write \
        square.and.pencil=edit,write,compose highlighter=mark scribble=draw scribble.variable=draw lasso=select eraser=delete,clear \
        eraser.line.dashed=clear eyedropper=colour,color eyedropper.halffull=colour,color scissors.circle=cut \
        selection.pin.in.out=select character.magnify@14.0=search character.bubble=language,translate character.phonetic=pronounce \
        globe.badge.chevron.backward=input,language abc=letters return=enter delete.left=backspace delete.right command=shortcut \
        option=shortcut control=shortcut shift=shortcut capslock escape arrow.uturn.backward=undo arrow.uturn.forward=redo \
        function=formula sum=formula x.squareroot=formula plus.forwardslash.minus=math number=hash,count
        """,
        .media: """
        sparkles=magic,new wand.and.stars=magic wand.and.rays=magic theatermasks=theatre,drama paintpalette=art,colour,color \
        paintbrush=art,draw paintbrush.pointed=art,draw play=start play.fill=start play.circle=start play.circle.fill=start \
        play.rectangle=video play.rectangle.fill=video pause pause.fill pause.circle playpause playpause.fill stop stop.fill \
        stop.circle record.circle=recording forward forward.fill backward backward.fill forward.end=next,skip \
        forward.end.fill=next,skip backward.end=previous,skip backward.end.fill=previous,skip gobackward.10=rewind goforward.10=skip \
        shuffle=random repeat=loop repeat.1=loop infinity=loop music.note=song,audio music.note.list=playlist,song \
        music.quarternote.3=song music.mic=karaoke,singing guitars=music,instrument pianokeys=music,instrument tuningfork=music \
        metronome=music,tempo waveform=audio,sound waveform.circle=audio,sound waveform.path=audio speaker=sound,volume \
        speaker.fill=sound,volume speaker.wave.1=sound,volume speaker.wave.2=sound,volume speaker.wave.3=sound,volume \
        speaker.wave.2.fill=sound,volume speaker.slash=mute,sound speaker.slash.fill=mute,sound speaker.wave.2.circle=sound,volume \
        ear=listen,hearing hifispeaker=music,sound radio=broadcast mic=microphone,record mic.fill=microphone,record mic.slash=mute \
        mic.circle=microphone,record recordingtape=record,cassette camera=photo camera.fill=photo camera.circle=photo \
        camera.viewfinder=screenshot,photo camera.aperture=photo camera.filters=photo,effect camera.macro=photo,flower \
        camera.on.rectangle=screenshot photo=image,picture photo.fill=image,picture photo.on.rectangle=images,gallery \
        photo.on.rectangle.angled=images,gallery photo.stack=images,gallery photo.artframe=image,wallpaper photo.circle=image \
        film=movie,video film.fill=movie,video film.stack=movies popcorn=movie,cinema movieclapper@14.0=film,video crop=image \
        crop.rotate=image rotate.left rotate.right aspectratio=image circle.lefthalf.filled=contrast \
        circle.righthalf.filled=contrast slider.horizontal.below.rectangle=adjust dot.radiowaves.left.and.right=broadcast,stream \
        captions.bubble=subtitles tv=television,video tv.fill=television,video play.tv=video,stream music.note.tv=video \
        play.square.stack=playlist rectangle.on.rectangle=pip,mirror timelapse=video slowmo=video perspective=image cube=3d \
        cube.fill=3d rotate.3d move.3d scale.3d
        """,
        .communication: """
        hand.raised=stop,privacy envelope=mail,email envelope.fill=mail,email envelope.open=mail,read envelope.badge=mail,unread \
        envelope.circle=mail,email paperplane=send paperplane.fill=send paperplane.circle=send bubble.left=chat,comment \
        bubble.left.fill=chat,comment bubble.right=chat,comment bubble.right.fill=chat,comment \
        bubble.left.and.bubble.right=chat,conversation bubble.left.and.bubble.right.fill=chat,conversation text.bubble=chat,comment \
        text.bubble.fill=chat,comment plus.bubble=chat,new quote.bubble=quote,comment quote.bubble.fill=quote,comment \
        ellipsis.bubble=chat,typing ellipsis.bubble.fill=chat,typing questionmark.bubble=question,help exclamationmark.bubble=report \
        checkmark.bubble=chat star.bubble=chat phone=call phone.fill=call phone.circle=call phone.connection=call phone.down=hang \
        phone.down.fill=hang phone.arrow.up.right=call phone.arrow.down.left=call,answer phone.badge.plus=call,new \
        bell=notification,alert bell.fill=notification,alert bell.circle=notification,alert bell.slash=mute,quiet \
        bell.badge=notification,alert megaphone=announce megaphone.fill=announce horn@14.0=announce headphones=listen \
        headphones.circle=listen at=email,mention hand.thumbsup=like,yes hand.thumbsup.fill=like,yes hand.thumbsdown=dislike,no \
        hand.thumbsdown.fill=dislike,no hand.wave=hello,bye hands.clap=applause face.smiling=emoji,happy \
        face.smiling.inverse=emoji,happy face.dashed=emoji mouth=speak person.wave.2=speak,talk person.line.dotted.person=meeting \
        rectangle.3.group.bubble.left=meeting tray.and.arrow.down.fill=inbox mail.stack=mail
        """,
        .web: """
        magnifyingglass=search,find magnifyingglass.circle=search,find globe=internet,website,language globe.americas=world,earth \
        globe.americas.fill=world,earth globe.europe.africa=world,earth globe.asia.australia=world,earth \
        globe.asia.australia.fill=world,earth globe.desk=world network=internet link=url,website link.circle=url,website \
        link.badge.plus=url,new personalhotspot=internet square.and.arrow.up=share,export square.and.arrow.up.fill=share,export \
        square.and.arrow.up.on.square=share,export square.and.arrow.up.circle=share,export arrowshape.turn.up.right=share,forward \
        arrowshape.turn.up.right.fill=share,forward arrowshape.turn.up.left=reply arrowshape.turn.up.left.2=reply,all \
        arrow.up.right.square=open,external arrow.up.forward.app=open,external cloud=online cloud.fill=online \
        arrow.down.circle=download arrow.down.circle.fill=download arrow.up.circle=upload arrow.up.circle.fill=upload \
        arrow.down.to.line=download arrow.up.to.line=upload wifi=internet,wireless wifi.circle=internet,wireless wifi.slash=offline \
        antenna.radiowaves.left.and.right=signal,wireless dot.radiowaves.right=rss,signal dot.radiowaves.up.forward=rss,signal \
        wave.3.right=signal,nfc cellularbars=signal qrcode=scan qrcode.viewfinder=scan barcode=scan barcode.viewfinder=scan \
        magnifyingglass.circle.fill=search,find rectangle.and.text.magnifyingglass=search \
        text.page.badge.magnifyingglass@15.0=search macwindow.on.rectangle=browser,window bookmark.circle=favorite,save \
        book.circle=wiki,read list.bullet.below.rectangle=feed square.on.square=tabs,copy square.on.square.dashed=tabs
        """,
        .development: """
        puzzlepiece.extension=plugin puzzlepiece=plugin shield=protect,secure shield.fill=protect,secure \
        checkmark.shield=protect,secure wrench.and.screwdriver=tools,repair hammer=build,tools terminal=shell,command,console \
        terminal.fill=shell,command,console chevron.left.forwardslash.chevron.right=code curlybraces=code,json \
        curlybraces.square=code,json ellipsis.curlybraces=code,json ladybug.fill=bug,debug hammer.fill=build hammer.circle=build \
        wrench.and.screwdriver.fill=tools,build cpu.fill=processor,chip server.rack=hosting cylinder=database cylinder.fill=database \
        cylinder.split.1x2=database cylinder.split.1x2.fill=database point.3.connected.trianglepath.dotted=graph,network \
        point.topleft.down.curvedto.point.bottomright.up=path,flow arrow.triangle.branch=git,branch arrow.triangle.merge=git,merge \
        arrow.triangle.pull=git,pull arrow.triangle.swap arrow.triangle.2.circlepath=sync,refresh shippingbox.circle=package \
        shippingbox.and.arrow.backward=release cube.transparent=module cube.transparent.fill=module square.stack.3d.down.right=stack \
        square.stack.3d.up.fill=layers,stack rectangle.connected.to.line.below=diagram flowchart=diagram flowchart.fill=diagram \
        app.connected.to.app.below.fill=diagram puzzlepiece.fill=plugin puzzlepiece.extension.fill=plugin \
        gearshape.2.fill=automation gearshape.arrow.triangle.2.circlepath=automation ant.fill=bug stethoscope.circle=diagnose \
        waveform.path.ecg=monitor waveform.path.ecg.rectangle=monitor chart.dots.scatter=data number.square=hash \
        lock.shield=security key.horizontal=token,password slider.horizontal.2.square@14.0=settings switch.programmable=toggle \
        command.circle=shortcut command.square=shortcut rectangle.and.pencil.and.ellipsis=form,password \
        text.and.command.macwindow=command apple.terminal@14.0=shell,console play.display=run checkmark.diamond=test \
        xmark.octagon=error,stop exclamationmark.octagon=error
        """,
        .devices: """
        bolt=fast,flash,power bolt.fill=fast,flash,power lightbulb=idea,tip lightbulb.fill=idea,tip gearshape=settings \
        gearshape.fill=settings gearshape.2=settings slider.horizontal.3=settings,adjust slider.vertical.3=settings,adjust \
        switch.2=toggle,settings dial.low=adjust power=off,shut restart=reboot sleep \
        gauge.with.dots.needle.67percent@14.0=speed,dashboard speedometer=speed desktopcomputer=mac,screen laptopcomputer=mac \
        display=screen,monitor display.2=screens,monitor pc=computer keyboard=type keyboard.fill=type computermouse=pointer \
        computermouse.fill=pointer cursorarrow=pointer,mouse cursorarrow.click=pointer,mouse cursorarrow.rays=pointer,mouse \
        hand.tap=touch,click printer=print printer.fill=print scanner=scan faxmachine=fax earbuds=audio,music \
        hifispeaker.2=audio,music gamecontroller=play,game gamecontroller.fill=play,game cpu=processor,chip memorychip=ram,chip \
        memorychip.fill=ram,chip battery.100=power battery.75=power battery.50=power battery.25=power,low battery.0=power,empty \
        battery.100.bolt=charging bolt.batteryblock=power minus.plus.batteryblock=power powerplug=power,electric \
        powerplug.fill=power,electric poweroutlet.type.a=power,socket cable.connector=plug cable.connector.horizontal=plug \
        externaldrive.connected.to.line.below=disk,network externaldrive.badge.wifi=disk,network internaldrive.fill=disk,storage \
        sdcard=memory,storage simcard=phone esim=phone mediastick=stream av.remote=control lightswitch.on=light lightbulb.led=light \
        lamp.desk=light lamp.floor=light fan@14.0=cool fan.desk=cool air.purifier air.conditioner.horizontal=cool \
        heater.vertical=heat washer=laundry refrigerator=kitchen oven=kitchen microwave=kitchen web.camera=video video.doorbell=door \
        lock.display=lock,screen lock.laptopcomputer=lock macwindow=window rectangle.split.2x1=window,split \
        rectangle.split.3x1=window,split rectangle.lefthalf.filled=window,left rectangle.righthalf.filled=window,right \
        rectangle.tophalf.filled=window,top rectangle.bottomhalf.filled=window,bottom \
        rectangle.center.inset.filled=window,centre,center rectangle.inset.filled=window,full menubar.rectangle=menu \
        dock.rectangle=dock menubar.dock.rectangle=desktop macwindow.badge.plus=window,new sidebar.left=panel sidebar.right=panel \
        light.max=brightness light.min=brightness flipphone=phone candybarphone=phone
        """,
        .time: """
        umbrella=rain hourglass=wait clock=time,hour clock.fill=time,hour clock.circle=time \
        clock.arrow.circlepath=time,history,recent clock.badge.checkmark=time alarm=time,wake alarm.fill=time,wake \
        timer=time,countdown timer.circle=time,countdown stopwatch=time stopwatch.fill=time hourglass.circle=time,wait \
        hourglass.bottomhalf.filled=time,wait hourglass.tophalf.filled=time,wait deskclock=time calendar=date,event,schedule \
        calendar.circle=date,event,schedule calendar.badge.plus=date,event,new calendar.badge.clock=date,time,schedule \
        calendar.day.timeline.left=date,schedule moon=night,dark,sleep moon.fill=night,dark,sleep moon.stars=night \
        moon.stars.fill=night moon.zzz=sleep,night moon.circle=night,dark zzz=sleep bed.double=sleep,hotel \
        bed.double.fill=sleep,hotel sun.max=day,light,bright sun.max.fill=day,light,bright sun.min=light,dim \
        sun.horizon@14.0=dawn,dusk sun.haze=weather sunrise=morning sunset=evening cloud.sun=weather cloud.sun.fill=weather \
        cloud.moon=weather,night cloud.rain=weather cloud.rain.fill=weather cloud.drizzle=weather,rain cloud.heavyrain=weather,rain \
        cloud.snow=weather,winter cloud.bolt=weather,storm cloud.bolt.rain=weather,storm cloud.fog=weather cloud.hail=weather \
        smoke=weather snowflake=cold,winter snowflake.circle=cold,winter wind=weather tornado=weather,storm hurricane=weather,storm \
        tropicalstorm=weather,storm thermometer.medium=temperature,weather thermometer.sun=temperature,hot \
        thermometer.snowflake=temperature,cold humidity=weather,water rainbow@14.0=weather umbrella.fill=rain,weather \
        barometer=weather aqi.medium=air,weather water.waves=sea beach.umbrella=summer,holiday
        """,
        .people: """
        flag flag.fill eye=view,look eye.slash=hide brain=mind,think brain.head.profile=mind,think eyeglasses=read,glasses \
        sunglasses@14.0 briefcase=work,business briefcase.fill=work,business suitcase=travel,trip backpack=school \
        graduationcap=school,study person=user,account person.fill=user,account person.circle=user,account \
        person.circle.fill=user,account person.crop.circle=user,account person.crop.circle.fill=user,account \
        person.crop.square=user,contact person.badge.plus=user,invite person.2=users,team person.2.fill=users,team \
        person.3=users,team person.3.fill=users,team person.text.rectangle=id,card person.crop.rectangle=contact \
        person.crop.rectangle.stack=contacts person.bust=user figure.stand=person figure.walk=person,walking \
        figure.run=person,running figure.wave=person,hello figure.2@14.0=people,friends figure.2.and.child.holdinghands=family \
        figure.and.child.holdinghands=family figure.hiking=sport figure.yoga=sport figure.pool.swim=sport \
        figure.outdoor.cycle=sport,bike house=home house.fill=home house.circle=home building=office building.fill=office \
        building.2=office,city building.2.fill=office,city building.columns=bank,museum building.columns.fill=bank,museum \
        storefront@14.0=shop tent=camp map=place,route map.fill=place,route map.circle=place,route mappin=place,location \
        mappin.circle=place,location mappin.and.ellipse=place,location location=place,gps location.fill=place,gps \
        location.circle=place,gps location.north=compass,direction signpost.right=direction signpost.left=direction \
        point.bottomleft.forward.to.point.topright.scurvepath@14.0=route,path airplane=flight,travel \
        airplane.departure=flight,travel airplane.arrival=flight,travel airplane.circle=flight,travel car=drive,travel \
        car.fill=drive,travel car.2=traffic bus=travel bus.fill=travel tram=train,travel tram.fill=train,travel cablecar=travel \
        ferry=ship,boat,travel sailboat=boat bicycle=bike,cycle scooter=travel truck.box@14.0=delivery,shipping \
        truck.box.fill@14.0=delivery,shipping fuelpump=gas,petrol parkingsign=car parkingsign.circle=car \
        ev.charger@14.0=car,electric mountain.2=nature,travel globe.central.south.asia=world door.left.hand.open=exit \
        door.left.hand.closed=room sofa=furniture,home chair=furniture,home chair.lounge=furniture,home shower=bath,home \
        bathtub=bath,home stairs=home
        """,
        .shapes: """
        star=favorite star.fill=favorite heart=like,love heart.fill=like,love target=goal,aim scope=aim,focus checkmark=done,ok \
        checkmark.circle=done,ok checkmark.circle.fill=done,ok checkmark.seal=verified xmark=close,cancel xmark.circle=close,cancel \
        plus=add plus.circle=add minus minus.circle=remove info.circle=about,help questionmark.circle=help \
        exclamationmark.triangle=warning,alert exclamationmark.circle=warning,alert ellipsis=more ellipsis.circle=more percent=sale \
        chart.bar=statistics chart.bar.fill=statistics chart.pie=statistics chart.pie.fill=statistics \
        chart.line.uptrend.xyaxis=statistics,stocks chart.xyaxis.line=statistics circle.hexagongrid=colours circle circle.fill \
        square square.fill triangle triangle.fill diamond diamond.fill hexagon hexagon.fill pentagon octagon rhombus capsule oval \
        rectangle rectangle.fill rectangle.portrait seal seal.fill app app.fill circle.dashed square.dashed circle.grid.2x2=grid \
        circle.grid.3x3=grid square.grid.2x2=grid,layout square.grid.2x2.fill=grid,layout square.grid.3x3=grid,layout \
        square.grid.3x3.fill=grid,layout rectangle.grid.1x2=layout rectangle.grid.2x2=layout rectangle.3.group=layout \
        square.split.2x1=layout square.split.2x2=layout squareshape.split.3x3=layout square.lefthalf.filled square.righthalf.filled \
        viewfinder=frame,focus line.3.horizontal=menu,list line.3.horizontal.decrease=filter \
        line.3.horizontal.decrease.circle=filter arrow.up arrow.down arrow.left arrow.right arrow.up.left arrow.up.right \
        arrow.down.left arrow.down.right arrow.left.circle arrow.right.circle arrow.right.circle.fill arrow.left.square \
        arrow.right.square arrow.up.square arrow.down.square arrow.left.and.right arrow.up.and.down \
        arrow.left.arrow.right=swap,switch arrow.up.arrow.down=sort,swap arrow.up.and.down.and.arrow.left.and.right=move \
        arrow.up.left.and.arrow.down.right=expand,full arrow.down.right.and.arrow.up.left=shrink,collapse \
        arrow.left.and.right.square=resize arrow.clockwise=refresh,reload arrow.counterclockwise=refresh,undo \
        arrow.clockwise.circle=refresh,reload arrow.counterclockwise.circle=refresh,undo arrow.2.squarepath=repeat,flip \
        arrow.triangle.2.circlepath.circle=sync arrow.turn.up.right=turn arrow.turn.down.right=turn arrow.uturn.left=back,undo \
        arrow.uturn.right=redo arrow.uturn.up arrow.uturn.down arrow.left.to.line arrow.right.to.line arrow.branch=split \
        arrow.merge=join arrowshape.right arrowshape.left arrowshape.up@14.0 arrowshape.down@14.0 arrowtriangle.up.fill \
        arrowtriangle.down.fill chevron.up chevron.down chevron.left=back chevron.right=next chevron.left.2=back \
        chevron.right.2=next chevron.up.chevron.down=sort chevron.up.circle chevron.down.circle chevron.left.circle \
        chevron.right.circle align.horizontal.left align.horizontal.center align.horizontal.right align.vertical.top \
        align.vertical.center align.vertical.bottom plus.square=add minus.square=remove plus.square.on.square=duplicate \
        checkmark.square=done xmark.square=close multiply=times divide equal lessthan greaterthan asterisk number.circle \
        a.circle=letter b.circle=letter c.circle=letter 1.circle=number 2.circle=number 3.circle=number
        """,
        .objects: """
        crown=king,best trophy=win,award medal=award rosette=award gift=present gift.fill=present lock=secure,private \
        lock.fill=secure,private lock.open=unlock key=password,secure key.fill=password,secure wrench.adjustable=tools \
        screwdriver=tools ruler=measure level=measure scalemass=weight cart=shop,buy cart.fill=shop,buy bag=shop,buy \
        bag.fill=shop,buy basket=shop creditcard=pay,money creditcard.fill=pay,money banknote=money,cash dollarsign.circle=money \
        yensign.circle=money eurosign.circle=money bitcoinsign.circle=money,crypto cup.and.saucer=coffee,tea,break \
        cup.and.saucer.fill=coffee,tea,break mug=coffee,tea wineglass=drink,bar fork.knife=food,restaurant birthday.cake=party,food \
        takeoutbag.and.cup.and.straw=food carrot=food,vegetable leaf=nature,eco leaf.fill=nature,eco tree=nature \
        flame=hot,fire,trending flame.fill=hot,fire,trending drop=water drop.fill=water pawprint=pet,animal pawprint.fill=pet,animal \
        dog@14.0=pet,animal cat@14.0=pet,animal bird=animal fish=animal tortoise=slow,animal hare=fast,animal ant=animal \
        ladybug=bug,animal pill=medicine,health pills=medicine,health cross.case=medicine,health stethoscope=doctor,health \
        bandage=health heart.text.square=health dumbbell=gym,fitness soccerball=sport,football basketball=sport tennisball=sport \
        baseball=sport dice=game,random die.face.5=game,random ticket=event ticket.fill=event binoculars=find,look atom=science \
        testtube.2=science,lab flask@14.0=science,lab fossil.shell=nature lifepreserver=help,support comb=hair balloon=party \
        party.popper=party
        """
    ]
}
