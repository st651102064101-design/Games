    @MainActor func captureTest(_ f:CombatField.Flight) {
        let frames:[CGFloat] = f.weapon.group>=6 ? [0.25,1.1] : [0.035,0.105]
        for interval in frames {
            let layer = Canvas { ctx,size in
                FieldOverlay.paint(&ctx,size,f,interval,reduced:false)
            }.frame(width:720,height:360)
            let render=ImageRenderer(content:layer)
            render.scale=1
            let name="\(side)-\(f.weapon)-\(f.remote)-\(Int(interval*1000)).png"
            if let data=render.uiImage?.pngData() {
                try? data.write(to:URL.documentsDirectory.appendingPathComponent(name))
                logTest("rendered "+name)
            }
        }
    }
