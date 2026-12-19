import SwiftUI
import NarplayerCore

/// What the player shows for a song: the cover picture, eight calm moving views, or a black screen.
/// The views use one of three colour moods (see SongColours), so they suit quiet and lively music alike.
/// The moving views are slow and soft. They follow the song's loudness averaged over a couple of
/// seconds, so they swell and settle with the music instead of jumping at every beat.
/// A click on the view, or the side arrows, move between them.
struct AudioVisual:View {
    @ObservedObject var model:PlayerModel
    @ObservedObject var clock:PlaybackClock
    /// The views in order. 0 is the cover picture; the last one is a black screen.
    static let names=["Cover","Ocean","Silk","Breath","Aurora","Horizon","Clouds","Pond","Lights","Dark"]
    var body:some View {
        switch model.visual {
        case 0: picture
        case Self.names.count-1: Color.black
        default:
            // When the song pauses, the view stays still where it is.
            TimelineView(.animation(minimumInterval:1.0/30.0,paused:!clock.playing)) { timeline in
                Canvas { context,size in draw(context,size,time:timeline.date.timeIntervalSinceReferenceDate) }
            }
        }
    }
    private func draw(_ context:GraphicsContext,_ size:CGSize,time:Double) {
        switch model.visual {
        case 1: ocean(context,size,time:time)
        case 2: silk(context,size,time:time)
        case 3: breath(context,size,time:time)
        case 4: aurora(context,size,time:time)
        case 5: horizon(context,size,time:time)
        case 6: clouds(context,size,time:time)
        case 7: pond(context,size,time:time)
        default: lights(context,size,time:time)
        }
    }
    var picture:some View {
        VStack(spacing:18) {
            ZStack {
                RoundedRectangle(cornerRadius:20,style:.continuous).fill(Color.white.opacity(0.08))
                if let artwork=model.artwork { Image(nsImage:artwork).resizable().scaledToFill() }
                else { Image(systemName:"music.note").font(.system(size:80,weight:.light)).foregroundStyle(.white.opacity(0.5)) }
            }.frame(width:260,height:260).clipShape(RoundedRectangle(cornerRadius:20,style:.continuous)).shadow(radius:20)
            VStack(spacing:6) {
                Text(verbatim:model.title).font(.system(size:20,weight:.semibold,design:.rounded)).foregroundStyle(.white).lineLimit(2).multilineTextAlignment(.center)
                if !model.artist.isEmpty { Text(verbatim:model.artist).font(.system(size:14)).foregroundStyle(.white.opacity(0.65)) }
            }.padding(.horizontal,40)
        }.padding(.bottom,80)
    }

    // MARK: Calm loudness

    /// The playhead in energy steps.
    var step:Double {
        let count=model.rhythm.energy.count
        guard count>0,model.duration>0 else { return 0 }
        return min(Double(count-1),max(0,clock.time/model.duration*Double(count)))
    }
    /// The length of one step in seconds.
    var stepSeconds:Double { model.rhythm.energy.isEmpty ? 0.05:max(0.005,model.duration/Double(model.rhythm.energy.count)) }
    /// Loudness from 0 to 1 near the playhead (`offset` seconds away), averaged over about `seconds`
    /// on each side with soft weights, so it rises and falls slowly. Square root makes quiet parts visible.
    func calm(_ seconds:Double=1.5,at offset:Double=0)->CGFloat {
        let values=model.rhythm.energy
        guard !values.isEmpty else { return 0.4 }
        let span=max(1,Int(seconds/stepSeconds)),center=Int(step+offset/stepSeconds)
        let low=max(0,center-span),high=min(values.count-1,center+span)
        guard low <= high else { return 0 }
        var sum:Float=0,weights:Float=0
        for i in low...high {
            let w=1-Float(abs(i-center))/Float(span+1)
            sum+=values[i]*w;weights+=w
        }
        return CGFloat(sqrt(max(0,sum/max(weights,0.0001))))
    }

    // MARK: Colours

    /// Dawn skies, sea and mist, in the chosen colour family (see SongPalette). How strong they are depends on the colour mood (see SongColours).
    /// Every colour goes through the chosen mood, keeping its own hue so it stays clean:
    /// Soft lifts it to a light, gentle pastel; Night makes it deep and quiet; Bright keeps it as it is.
    func rgb(_ r:Double,_ g:Double,_ b:Double)->Color {
        let high=max(r,g,b),low=min(r,g,b),range=high-low
        var hue=0.0
        if range>0 {
            if high == r { hue=((g-b)/range).truncatingRemainder(dividingBy:6) }
            else if high == g { hue=(b-r)/range+2 }
            else { hue=(r-g)/range+4 }
            hue=(hue/6+1).truncatingRemainder(dividingBy:1)
        }
        let family=model.palette.map(hue:hue,saturation:high>0 ? range/high:0,cover:model.coverTone)
        let mood=model.colours.tone
        return Color(hue:family.hue,saturation:min(1,family.saturation*mood.saturation),brightness:min(1,mood.floor+high*mood.scale))
    }
    var mist:Color { rgb(0.88,0.90,0.98) }
    var sky:Color { rgb(0.62,0.80,0.96) }
    var sea:Color { rgb(0.40,0.66,0.88) }
    var seafoam:Color { rgb(0.52,0.84,0.82) }
    var lagoon:Color { rgb(0.26,0.56,0.66) }
    var lavender:Color { rgb(0.78,0.72,0.97) }
    var peach:Color { rgb(1.0,0.80,0.68) }
    var blush:Color { rgb(0.96,0.66,0.74) }
    var mint:Color { rgb(0.55,0.95,0.78) }

    /// The sky behind a view: a gentle gradient from top to bottom.
    private func background(_ context:GraphicsContext,_ size:CGSize,_ top:Color,_ bottom:Color) {
        context.fill(Path(CGRect(origin:.zero,size:size)),with:.linearGradient(Gradient(colors:[top,bottom]),startPoint:.zero,endPoint:CGPoint(x:0,y:size.height)))
    }
    /// A smooth wave across the width: two slow sines on top of each other.
    private func wave(_ x:CGFloat,_ width:CGFloat,time:Double,seed:Double,speed:Double)->CGFloat {
        let u=Double(x/max(1,width))*2 * .pi
        return CGFloat(0.62*sin(u*1.1+time*speed+seed)+0.38*sin(u*2.3-time*speed*0.7+seed*1.7))
    }
    private func circle(_ center:CGPoint,_ radius:CGFloat)->Path { Path(ellipseIn:CGRect(x:center.x-radius,y:center.y-radius,width:radius*2,height:radius*2)) }
    /// A soft round light that fades out at its edge.
    private func glow(_ context:GraphicsContext,_ center:CGPoint,_ radius:CGFloat,_ color:Color,_ strength:Double) {
        context.fill(circle(center,radius),with:.radialGradient(Gradient(colors:[color.opacity(strength),color.opacity(strength*0.45),color.opacity(0)]),center:center,startRadius:0,endRadius:radius))
    }

    // MARK: Views

    /// Layers of slow waves under a dawn sky. They rise a little in the loud parts.
    func ocean(_ context:GraphicsContext,_ size:CGSize,time:Double) {
        background(context,size,rgb(0.50,0.56,0.80),rgb(0.80,0.74,0.86))
        glow(context,CGPoint(x:size.width*0.72,y:size.height*0.36),min(size.width,size.height)*0.35,peach,0.55)
        let loud=calm(2),colors=[mist,sky,seafoam,sea,lagoon]
        for layer in 0..<5 {
            let depth=CGFloat(layer)/4
            let base=size.height*(0.46+0.1*depth)
            let amplitude=size.height*(0.025+0.06*loud)*(0.7+0.5*depth)
            var path=Path()
            path.move(to:CGPoint(x:0,y:size.height))
            for x in stride(from:CGFloat(0),through:size.width+4,by:4) {
                path.addLine(to:CGPoint(x:x,y:base+amplitude*wave(x,size.width,time:time,seed:Double(layer)*1.9,speed:0.16+0.05*Double(layer))))
            }
            path.addLine(to:CGPoint(x:size.width,y:size.height));path.closeSubpath()
            let color=colors[layer]
            context.fill(path,with:.linearGradient(Gradient(colors:[color.opacity(0.55+0.1*Double(depth)),lagoon.opacity(0.85)]),startPoint:CGPoint(x:0,y:base-amplitude),endPoint:CGPoint(x:0,y:size.height)))
        }
    }
    /// Thin lines that float across a lavender evening like silk in the wind.
    func silk(_ context:GraphicsContext,_ size:CGSize,time:Double) {
        background(context,size,rgb(0.40,0.42,0.68),rgb(0.66,0.58,0.78))
        let loud=calm(1.5),lines=11,mid=size.height/2
        let shading=GraphicsContext.Shading.linearGradient(Gradient(colors:[sky.opacity(0),sky,mist,peach,blush.opacity(0)]),startPoint:.zero,endPoint:CGPoint(x:size.width,y:0))
        for line in 0..<lines {
            let spread=CGFloat(line)/CGFloat(lines-1)-0.5
            var path=Path()
            for x in stride(from:CGFloat(0),through:size.width+3,by:3) {
                let t=Double(x/size.width),envelope=CGFloat(sin(t * .pi))
                let y=mid+spread*size.height*0.12+envelope*size.height*(0.06+0.12*loud)*wave(x,size.width,time:time,seed:Double(line)*0.45,speed:0.22)
                if x == 0 { path.move(to:CGPoint(x:x,y:y)) } else { path.addLine(to:CGPoint(x:x,y:y)) }
            }
            context.stroke(path,with:.color(mist.opacity(0.10)),lineWidth:8)
            var thin=context;thin.opacity=0.55+0.4*Double(1-abs(spread)*2)
            thin.stroke(path,with:shading,lineWidth:1.6)
        }
    }
    /// A warm light that breathes slowly in the middle, with soft ripples drifting outward.
    func breath(_ context:GraphicsContext,_ size:CGSize,time:Double) {
        background(context,size,rgb(0.36,0.44,0.70),rgb(0.62,0.56,0.78))
        let loud=calm(2.5),side=min(size.width,size.height),center=CGPoint(x:size.width/2,y:size.height/2)
        for ripple in 0..<5 {
            let progress=(time/16+Double(ripple)/5).truncatingRemainder(dividingBy:1)
            let radius=side*(0.14+CGFloat(progress)*0.5)
            context.stroke(circle(center,radius),with:.color(mist.opacity(pow(1-progress,2)*0.45)),lineWidth:2)
        }
        // In for about five seconds, out for about five: a slow breath.
        let breathing=CGFloat(sin(time*2 * .pi/10))
        let radius=side*(0.17+0.025*breathing+0.07*loud)
        glow(context,center,radius*2,lavender,0.45)
        glow(context,center,radius,peach,0.95)
    }
    /// Bright curtains of light that drift across a clear night sky.
    func aurora(_ context:GraphicsContext,_ size:CGSize,time:Double) {
        background(context,size,rgb(0.10,0.20,0.36),rgb(0.20,0.36,0.50))
        // A few stars that twinkle slowly.
        for star in 0..<70 {
            let x=size.width*CGFloat(seeded(star,1)),y=size.height*CGFloat(seeded(star,2))*0.9
            let shine=0.25+0.35*(0.5+0.5*sin(time*0.4+seeded(star,3)*6.3))
            let r:CGFloat=seeded(star,4)>0.85 ? 1.5:0.9
            context.fill(circle(CGPoint(x:x,y:y),r),with:.color(.white.opacity(shine)))
        }
        let loud=calm(2.5)
        var light=context;if model.colours == .bright { light.blendMode = .plusLighter }
        for (index,color) in [mint,sky,lavender].enumerated() {
            let base=size.height*(0.32+0.08*CGFloat(index))
            let tall=size.height*(0.16+0.10*loud)
            var path=Path(),points:[CGPoint]=[]
            for x in stride(from:CGFloat(0),through:size.width+6,by:6) {
                points.append(CGPoint(x:x,y:base+size.height*0.07*wave(x,size.width,time:time,seed:Double(index)*2.1,speed:0.07+0.02*Double(index))))
            }
            path.move(to:CGPoint(x:points[0].x,y:points[0].y-tall))
            for p in points { path.addLine(to:CGPoint(x:p.x,y:p.y-tall)) }
            for p in points.reversed() { path.addLine(to:CGPoint(x:p.x,y:p.y+tall*0.25)) }
            path.closeSubpath()
            light.fill(path,with:.linearGradient(Gradient(stops:[.init(color:color.opacity(0),location:0),.init(color:color.opacity(0.34+0.14*Double(loud)),location:0.78),.init(color:color.opacity(0),location:1)]),startPoint:CGPoint(x:0,y:base-tall-size.height*0.07),endPoint:CGPoint(x:0,y:base+tall*0.25+size.height*0.07)))
        }
    }
    /// The song as a soft landscape at sunset that drifts slowly past: the hills are its loud and quiet
    /// parts, about twenty seconds each side of now. What has played is peach; what is still to come is blue.
    func horizon(_ context:GraphicsContext,_ size:CGSize,time:Double) {
        background(context,size,rgb(0.44,0.50,0.76),rgb(0.92,0.74,0.74))
        let mid=size.height*0.58,reach=20.0,spacing:CGFloat=10,tallest=size.height*0.32
        var top:[CGPoint]=[]
        for x in stride(from:CGFloat(0),through:size.width+spacing,by:spacing) {
            let seconds=(Double(x/size.width)-0.5)*2*reach
            // A power curve gives the hills more shape in songs that stay loud.
            let height=0.06+0.94*pow(calm(1.1,at:seconds),2.5)
            let ripple=CGFloat(0.015*sin(Double(x)*0.012+time*0.25))
            top.append(CGPoint(x:x,y:mid-tallest*(height+ripple)))
        }
        var ridge=Path(),hills=Path()
        ridge.move(to:top[0]);hills.move(to:CGPoint(x:0,y:mid));hills.addLine(to:top[0])
        for i in 1..<top.count {
            // Through the middle of each pair of points: a smooth curve without corners.
            let middle=CGPoint(x:(top[i-1].x+top[i].x)/2,y:(top[i-1].y+top[i].y)/2)
            ridge.addQuadCurve(to:middle,control:top[i-1]);hills.addQuadCurve(to:middle,control:top[i-1])
        }
        hills.addLine(to:CGPoint(x:size.width,y:mid));hills.closeSubpath()
        // Still water below the hills.
        context.fill(Path(CGRect(x:0,y:mid,width:size.width,height:size.height-mid)),with:.linearGradient(Gradient(colors:[sea.opacity(0.75),lagoon]),startPoint:CGPoint(x:0,y:mid),endPoint:CGPoint(x:0,y:size.height)))
        func paint(_ c:GraphicsContext,fill:Double,line:Double) {
            for (half,color) in [(0,peach),(1,sky)] {
                var side=c
                side.clip(to:Path(CGRect(x:size.width/2*CGFloat(half),y:0,width:size.width/2,height:size.height)))
                side.fill(hills,with:.linearGradient(Gradient(colors:[color.opacity(fill),color.opacity(fill*0.5)]),startPoint:CGPoint(x:0,y:mid-tallest),endPoint:CGPoint(x:0,y:mid)))
                side.stroke(ridge,with:.color(mist.opacity(line)),lineWidth:1.5)
            }
        }
        paint(context,fill:0.85,line:0.8)
        // Their reflection, mirrored about the water line and flattened a little.
        var water=context;water.opacity=0.35
        water.translateBy(x:0,y:mid*1.6);water.scaleBy(x:1,y:-0.6)
        paint(water,fill:0.7,line:0.4)
        // Now: a faint line of light.
        var now=Path();now.move(to:CGPoint(x:size.width/2,y:mid-tallest*1.2));now.addLine(to:CGPoint(x:size.width/2,y:mid+tallest*0.5))
        context.stroke(now,with:.linearGradient(Gradient(colors:[.white.opacity(0),.white.opacity(0.6),.white.opacity(0)]),startPoint:CGPoint(x:0,y:mid-tallest*1.2),endPoint:CGPoint(x:0,y:mid+tallest*0.5)),lineWidth:1.2)
    }
    /// Soft clouds that drift slowly across a light blue sky. They swell a little in the loud parts.
    func clouds(_ context:GraphicsContext,_ size:CGSize,time:Double) {
        background(context,size,rgb(0.42,0.62,0.88),rgb(0.78,0.86,0.95))
        let loud=calm(3),side=min(size.width,size.height)
        for cloud in 0..<7 {
            // Each cloud crosses the sky in one to two minutes, then comes round again.
            let speed=0.008+0.006*seeded(cloud,1)
            let across=(seeded(cloud,2)+time*speed).truncatingRemainder(dividingBy:1)
            let center=CGPoint(x:-size.width*0.25+CGFloat(across)*size.width*1.5,y:size.height*CGFloat(0.12+0.6*seeded(cloud,3)))
            let scale=side*CGFloat(0.10+0.08*seeded(cloud,4))*(1+0.12*loud)
            // A cloud is a few soft puffs side by side.
            for puff in 0..<5 {
                let dx=CGFloat(puff-2)*scale*0.55,dy=CGFloat(sin(Double(puff)*1.7+Double(cloud)))*scale*0.18
                let r=scale*CGFloat(0.7+0.5*seeded(cloud,10+puff))
                glow(context,CGPoint(x:center.x+dx,y:center.y+dy),r,rgb(1,1,1),0.55)
            }
        }
    }
    /// A still pond: drops fall here and there, and their rings spread slowly and fade.
    func pond(_ context:GraphicsContext,_ size:CGSize,time:Double) {
        background(context,size,rgb(0.26,0.54,0.62),rgb(0.40,0.66,0.66))
        let loud=calm(2),side=max(size.width,size.height),every=1.6,life=9.0
        // Light on the water.
        glow(context,CGPoint(x:size.width*0.3,y:size.height*0.25),side*0.45,mist,0.18)
        let latest=Int(time/every)
        for drop in (latest-Int(life/every))...latest {
            let age=time-Double(drop)*every
            guard age >= 0,age<life else { continue }
            let t=age/life
            let center=CGPoint(x:size.width*CGFloat(0.1+0.8*seeded(drop,1)),y:size.height*CGFloat(0.1+0.75*seeded(drop,2)))
            for ring in 0..<3 {
                let r=side*CGFloat(t)*0.28-CGFloat(ring)*side*0.018
                guard r>0 else { continue }
                let fade=pow(1-t,1.6)*(0.45+0.3*Double(loud))*(1-Double(ring)*0.28)
                context.stroke(Path(ellipseIn:CGRect(x:center.x-r,y:center.y-r*0.55,width:r*2,height:r*1.1)),with:.color(mist.opacity(fade)),lineWidth:1.6)
            }
        }
    }
    /// Soft round lights that rise slowly and fade, like lanterns far away.
    func lights(_ context:GraphicsContext,_ size:CGSize,time:Double) {
        background(context,size,rgb(0.32,0.30,0.56),rgb(0.62,0.48,0.68))
        let loud=calm(2.5),side=min(size.width,size.height),colors=[peach,lavender,sky,blush]
        var light=context;if model.colours == .bright { light.blendMode = .plusLighter }
        for lamp in 0..<26 {
            // Each light takes 25 to 45 seconds to rise across the screen.
            let rise=(seeded(lamp,1)+time/(25+20*seeded(lamp,2))).truncatingRemainder(dividingBy:1)
            let x=size.width*CGFloat(seeded(lamp,3))+CGFloat(sin(time*0.15+Double(lamp)))*side*0.03
            let y=size.height*(1.1-CGFloat(rise)*1.2)
            let r=side*CGFloat(0.03+0.07*seeded(lamp,4))*(1+0.15*loud)
            let fade=sin(rise * .pi)
            glow(light,CGPoint(x:x,y:y),r,colors[lamp%colors.count],0.55*fade)
        }
    }
    /// A steady random number from 0 to 1, so the stars stay in place.
    func seeded(_ seed:Int,_ salt:Int)->Double {
        var x=UInt64(bitPattern:Int64(seed &* 7919 &+ salt &* 104_729 &+ 1))
        x ^= x>>33;x &*= 0xff51afd7ed558ccd;x ^= x>>33;x &*= 0xc4ceb9fe1a85ec53;x ^= x>>33
        return Double(x%100_000)/100_000
    }
}

/// The colour family of the song views. Dawn is the views' own colours; the others move every colour
/// into one family of hues and keep its light and dark, so each view stays as it is drawn, only in other colours.
/// Album takes the main colour of the song's cover picture.
enum SongPalette:String,CaseIterable {
    case dawn,sunset,forest,berry,mono,album
    static let key="songPalette"
    var name:String { rawValue.capitalized }
    /// The hue the views are drawn around (their blue), and how far each colour keeps from it.
    static let home=0.58
    /// A colour's hue and saturation in this family. `cover` is the cover's main hue and saturation, if it has one.
    func map(hue:Double,saturation:Double,cover:(hue:Double,saturation:Double)?)->(hue:Double,saturation:Double) {
        func around(_ centre:Double,_ spread:Double,_ strength:Double)->(hue:Double,saturation:Double) {
            var away=hue-Self.home;away-=away.rounded()
            return ((centre+away*spread+2).truncatingRemainder(dividingBy:1),min(1,saturation*strength))
        }
        switch self {
        case .dawn: return (hue,saturation)
        case .sunset: return around(0.04,0.25,1.1)
        case .forest: return around(0.36,0.25,0.9)
        case .berry: return around(0.88,0.25,1)
        case .mono: return (hue,0)
        case .album:
            guard let cover else { return (hue,saturation) }
            return around(cover.hue,0.25,min(1.1,max(0.35,cover.saturation*1.6)))
        }
    }
}

/// How strong the colours of the song views are. C moves to the next mood; View › Song Colours picks one.
enum SongColours:Int,CaseIterable {
    case soft,night,bright
    var name:String { switch self { case .soft:return "Soft";case .night:return "Night";case .bright:return "Bright" } }
    /// How a colour changes: its saturation is multiplied, and its brightness becomes floor + brightness × scale.
    var tone:(saturation:Double,floor:Double,scale:Double) {
        switch self {
        case .soft: return (0.55,0.50,0.46)
        case .night: return (1.15,0.10,0.40)
        case .bright: return (1,0,1)
        }
    }
}
