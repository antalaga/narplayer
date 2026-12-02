import SwiftUI
import NarplayerCore

/// What the player shows for a song: the cover picture, five moving wave styles that follow the song's
/// real loudness, four styles that hit with its beats, or a black screen. A click on it moves to the next one.
/// The moving styles show no title: only the picture view does.
struct AudioVisual:View {
    @ObservedObject var model:PlayerModel
    @ObservedObject var clock:PlaybackClock
    var body:some View {
        switch model.visual {
        case 0: picture
        case 10: Color.black
        default:
            if clock.playing {
                TimelineView(.animation(minimumInterval:1.0/30.0)) { timeline in
                    Canvas { context,size in draw(context,size,phase:timeline.date.timeIntervalSinceReferenceDate) }
                }
            } else {
                Canvas { context,size in draw(context,size,phase:0) }
            }
        }
    }
    private func draw(_ context:GraphicsContext,_ size:CGSize,phase:Double) {
        switch model.visual {
        case 1: bars(context,size)
        case 2: scope(context,size,phase:phase)
        case 3: ring(context,size,phase:phase)
        case 4: scrolling(context,size)
        case 5: pulse(context,size,phase:phase)
        case 6: shockwave(context,size,phase:phase)
        case 7: fireworks(context,size)
        case 8: tunnel(context,size,phase:phase)
        default: glitch(context,size,phase:phase)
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

    // MARK: Loudness

    /// The peak index at the playhead.
    var position:Int {
        guard !model.peaks.isEmpty,model.duration>0 else { return 0 }
        return min(model.peaks.count-1,max(0,Int(clock.time/model.duration*Double(model.peaks.count))))
    }
    /// Loudness from 0 to 1, `offset` bins from the playhead. Square root makes quiet parts visible.
    func level(_ offset:Int)->CGFloat {
        guard !model.peaks.isEmpty else { return 0.15 }
        let index=min(model.peaks.count-1,max(0,position+offset))
        return CGFloat(sqrt(max(0,min(1,model.peaks[index]))))
    }
    var accent:Color { .narplayer }

    // MARK: Styles

    /// Bars that rise and fall around the middle line.
    func bars(_ context:GraphicsContext,_ size:CGSize) {
        let count=56,gap:CGFloat=4,width=min(18,(size.width*0.8-gap*CGFloat(count))/CGFloat(count))
        let total=CGFloat(count)*(width+gap),left=(size.width-total)/2,mid=size.height/2
        for i in 0..<count {
            let h=max(4,level(i-count/2)*size.height*0.38)
            let rect=CGRect(x:left+CGFloat(i)*(width+gap),y:mid-h,width:width,height:h*2)
            context.fill(Path(roundedRect:rect,cornerRadius:width/2),with:.linearGradient(Gradient(colors:[accent,.white.opacity(0.9),accent]),startPoint:CGPoint(x:0,y:rect.minY),endPoint:CGPoint(x:0,y:rect.maxY)))
        }
    }
    /// Three soft lines that swing with the loudness, like an oscilloscope.
    func scope(_ context:GraphicsContext,_ size:CGSize,phase:Double) {
        let amplitude=level(0)*size.height*0.3+6
        for layer in 0..<3 {
            var path=Path()
            let frequency=2.0+Double(layer)*1.3,speed=1.8+Double(layer)*0.7
            for x in stride(from:0,through:size.width,by:3) {
                let t=Double(x/size.width)
                let envelope=sin(t * .pi)
                let y=size.height/2+amplitude*CGFloat(envelope*sin(t*frequency*2 * .pi+phase*speed))
                if x == 0 { path.move(to:CGPoint(x:x,y:y)) } else { path.addLine(to:CGPoint(x:x,y:y)) }
            }
            context.stroke(path,with:.color(layer == 0 ? .white:accent.opacity(0.7-Double(layer)*0.2)),lineWidth:layer == 0 ? 3:2)
        }
    }
    /// Bars around a slowly turning circle.
    func ring(_ context:GraphicsContext,_ size:CGSize,phase:Double) {
        let center=CGPoint(x:size.width/2,y:size.height/2),radius=min(size.width,size.height)*0.2,count=96
        for i in 0..<count {
            let angle=Double(i)/Double(count)*2 * .pi+phase*0.15
            let length=8+level(i-count/2)*min(size.width,size.height)*0.22
            var path=Path()
            path.move(to:CGPoint(x:center.x+cos(angle)*radius,y:center.y+sin(angle)*radius))
            path.addLine(to:CGPoint(x:center.x+cos(angle)*(radius+length),y:center.y+sin(angle)*(radius+length)))
            context.stroke(path,with:.color(i%2 == 0 ? accent:.white.opacity(0.85)),style:StrokeStyle(lineWidth:3,lineCap:.round))
        }
        context.fill(Path(ellipseIn:CGRect(x:center.x-radius*0.8,y:center.y-radius*0.8,width:radius*1.6,height:radius*1.6)),with:.color(.white.opacity(0.06+Double(level(0))*0.12)))
    }
    /// The song's waveform moving past a line in the middle: what was, and what comes.
    func scrolling(_ context:GraphicsContext,_ size:CGSize) {
        let count=160,width=size.width/CGFloat(count),mid=size.height/2
        for i in 0..<count {
            let h=max(2,level(i-count/2)*size.height*0.32)
            let rect=CGRect(x:CGFloat(i)*width+1,y:mid-h,width:max(1,width-2),height:h*2)
            context.fill(Path(roundedRect:rect,cornerRadius:1),with:.color(i<count/2 ? accent:.white.opacity(0.35)))
        }
        var line=Path();line.move(to:CGPoint(x:size.width/2,y:mid-size.height*0.38));line.addLine(to:CGPoint(x:size.width/2,y:mid+size.height*0.38))
        context.stroke(line,with:.color(.white),lineWidth:2)
    }
    /// Rings that grow outward with each loud moment.
    func pulse(_ context:GraphicsContext,_ size:CGSize,phase:Double) {
        let center=CGPoint(x:size.width/2,y:size.height/2),base=min(size.width,size.height)*0.12,loud=level(0)
        for ring in 0..<6 {
            let progress=(phase*0.35+Double(ring)/6).truncatingRemainder(dividingBy:1)
            let radius=base+CGFloat(progress)*min(size.width,size.height)*0.45
            context.stroke(Path(ellipseIn:CGRect(x:center.x-radius,y:center.y-radius,width:radius*2,height:radius*2)),with:.color(accent.opacity((1-progress)*0.8)),lineWidth:2+loud*6)
        }
        let core=base*(0.8+loud*0.9)
        context.fill(Path(ellipseIn:CGRect(x:center.x-core,y:center.y-core,width:core*2,height:core*2)),with:.radialGradient(Gradient(colors:[.white,accent]),center:center,startRadius:0,endRadius:core))
    }

    // MARK: Beats

    /// The playhead in steps, with the fraction, for smooth motion.
    var step:Double {
        let count=model.rhythm.energy.count
        guard count>0,model.duration>0 else { return 0 }
        return min(Double(count-1),max(0,clock.time/model.duration*Double(count)))
    }
    /// The length of one step in seconds.
    var stepSeconds:Double { model.rhythm.energy.isEmpty ? 0.05:max(0.005,model.duration/Double(model.rhythm.energy.count)) }
    /// Energy from 0 to 1 at `offset` steps from the playhead, blended between steps.
    func energy(_ offset:Double=0)->CGFloat {
        let values=model.rhythm.energy
        guard !values.isEmpty else { return 0.12 }
        let at=min(Double(values.count-1),max(0,step+offset)),low=Int(at),high=min(values.count-1,low+1),f=Float(at-Double(low))
        return CGFloat(values[low]*(1-f)+values[high]*f)
    }
    /// The beats of the last `seconds`, newest first, with their age in seconds and their strength.
    func recentBeats(_ seconds:Double)->[(index:Int,age:Double,strength:Double)] {
        let rhythm=model.rhythm,now=step
        return rhythm.beats(before:Int(now),span:Int(seconds/stepSeconds)+1).map { ($0,(now-Double($0))*stepSeconds,Double(rhythm.onsets[$0])) }
    }
    /// The punch of the latest beats: it jumps up at a hit and fades in about a fifth of a second.
    var kick:CGFloat {
        CGFloat(recentBeats(0.8).map { $0.strength*exp(-$0.age/0.14) }.max() ?? 0)
    }
    /// Distance travelled: fast in loud parts, slow in quiet parts.
    var travel:Double {
        let values=model.rhythm.travel
        guard !values.isEmpty else { return 0 }
        let low=Int(step),high=min(values.count-1,low+1),f=step-Double(low)
        return Double(values[low])*(1-f)+Double(values[high])*f
    }
    /// A steady random number from 0 to 1 for a seed, so a burst looks the same on every frame.
    func random(_ seed:Int,_ salt:Int)->Double {
        var x=UInt64(bitPattern:Int64(seed &* 7919 &+ salt &* 104_729 &+ 1))
        x ^= x>>33;x &*= 0xff51afd7ed558ccd;x ^= x>>33;x &*= 0xc4ceb9fe1a85ec53;x ^= x>>33
        return Double(x%100_000)/100_000
    }
    /// The whole picture jumps a little at each hit.
    func shaken(_ context:GraphicsContext,phase:Double,amount:CGFloat)->GraphicsContext {
        var shaken=context
        shaken.translateBy(x:CGFloat(sin(phase*91.7))*amount,y:CGFloat(cos(phase*73.3))*amount)
        return shaken
    }
    var light:Color { Color(red:1,green:0.62,blue:0.68) }

    /// A thick ring bursts out from the middle at every beat, and the screen flashes.
    func shockwave(_ context:GraphicsContext,_ size:CGSize,phase:Double) {
        let punch=kick,side=min(size.width,size.height),center=CGPoint(x:size.width/2,y:size.height/2)
        context.fill(Path(CGRect(origin:.zero,size:size)),with:.color(accent.opacity(Double(punch)*0.28)))
        let c=shaken(context,phase:phase,amount:punch*16)
        let life=1.5,base=side*0.08
        for (index,beat) in recentBeats(life).enumerated().reversed() {
            let t=beat.age/life,spread=1-pow(1-t,3)
            let radius=base+CGFloat(spread)*hypot(size.width,size.height)*0.55
            let width=CGFloat(pow(1-t,2)*beat.strength)*side*0.07+1
            let color:Color=(beat.index%3 == 0) ? .white:(index%2 == 0 ? accent:light)
            c.stroke(Path(ellipseIn:CGRect(x:center.x-radius,y:center.y-radius,width:radius*2,height:radius*2)),with:.color(color.opacity((1-t)*0.95)),lineWidth:width)
        }
        // Spikes from the core, turning with the music.
        let spikes=16,turn=travel*0.02
        for i in 0..<spikes {
            let angle=Double(i)/Double(spikes)*2 * .pi+turn
            let length=side*(0.04+0.32*punch*CGFloat(0.5+random(i,Int(step)/4)*0.5))
            var path=Path()
            path.move(to:CGPoint(x:center.x+cos(angle)*base,y:center.y+sin(angle)*base))
            path.addLine(to:CGPoint(x:center.x+cos(angle)*(base+length),y:center.y+sin(angle)*(base+length)))
            c.stroke(path,with:.color(.white.opacity(0.35+Double(punch)*0.6)),style:StrokeStyle(lineWidth:2+punch*4,lineCap:.round))
        }
        let core=base*(0.7+energy()*0.5+punch*0.9)
        c.fill(Path(ellipseIn:CGRect(x:center.x-core,y:center.y-core,width:core*2,height:core*2)),with:.radialGradient(Gradient(colors:[.white,light,accent]),center:center,startRadius:0,endRadius:core))
    }
    /// Every beat sets off a burst of sparks somewhere on the screen. The sparks fly out and fall.
    func fireworks(_ context:GraphicsContext,_ size:CGSize) {
        let side=min(size.width,size.height),life=1.8
        var glow=context;glow.blendMode = .plusLighter
        for beat in recentBeats(life) {
            let t=beat.age/life,fade=pow(1-t,1.4)
            let origin=CGPoint(x:size.width*(0.18+0.64*random(beat.index,1)),y:size.height*(0.2+0.45*random(beat.index,2)))
            let colors:[Color]=[accent,.white,light,Color(red:1,green:0.85,blue:0.5)]
            let color=colors[Int(random(beat.index,3)*4)%4]
            // A flash at the start.
            if beat.age<0.15 {
                let r=side*0.09*CGFloat(1-beat.age/0.15)*CGFloat(beat.strength)
                glow.fill(Path(ellipseIn:CGRect(x:origin.x-r,y:origin.y-r,width:r*2,height:r*2)),with:.radialGradient(Gradient(colors:[.white,color.opacity(0)]),center:origin,startRadius:0,endRadius:r))
            }
            let sparks=44
            for i in 0..<sparks {
                let angle=Double(i)/Double(sparks)*2 * .pi+random(beat.index,10+i)*0.3
                let speed=side*(0.25+0.45*random(beat.index,100+i))*CGFloat(0.5+beat.strength*0.5)
                func place(_ age:Double)->CGPoint {
                    let out=CGFloat((1-exp(-age*2.6))/2.6)*speed*2.2
                    return CGPoint(x:origin.x+CGFloat(cos(angle))*out,y:origin.y+CGFloat(sin(angle))*out+CGFloat(age*age)*side*0.12)
                }
                let head=place(beat.age),tail=place(max(0,beat.age-0.07))
                var trail=Path();trail.move(to:tail);trail.addLine(to:head)
                glow.stroke(trail,with:.color(color.opacity(fade*0.9)),style:StrokeStyle(lineWidth:CGFloat(1+2.5*(1-t)),lineCap:.round))
            }
        }
    }
    /// A tunnel of rings that rushes towards you with the loudness and snaps round at each beat.
    func tunnel(_ context:GraphicsContext,_ size:CGSize,phase:Double) {
        let punch=kick,center=CGPoint(x:size.width/2,y:size.height/2),reach=hypot(size.width,size.height)*0.62
        var c=shaken(context,phase:phase,amount:punch*10)
        c.translateBy(x:center.x,y:center.y);c.scaleBy(x:1+punch*0.14,y:1+punch*0.14)
        // A sixth of a turn at each beat, with a quick ease into place.
        let now=Int(step),count=model.rhythm.beatCount(upTo:now)
        let lastAge=recentBeats(2).first?.age ?? 9
        let snap=(Double(count)-exp(-lastAge/0.09))*Double.pi/3
        let rings=16,z=travel*0.05+phase*0.03
        for i in 0..<rings {
            let depth=(Double(i)/Double(rings)+z).truncatingRemainder(dividingBy:1)
            let radius=CGFloat(pow(depth,2.4))*reach
            guard radius>2 else { continue }
            let turn=snap+depth*0.9
            var path=Path()
            for corner in 0...6 {
                let angle=turn+Double(corner)/6*2 * .pi
                let point=CGPoint(x:cos(angle)*radius,y:sin(angle)*radius)
                if corner == 0 { path.move(to:point) } else { path.addLine(to:point) }
            }
            let bright=(i+count)%4 == 0
            c.stroke(path,with:.color((bright ? Color.white:accent).opacity(min(1,depth*1.6)*(0.55+Double(punch)*0.45))),lineWidth:1+CGFloat(depth)*(4+punch*14))
        }
        let core=reach*0.018*(1+punch*1.6)
        c.fill(Path(ellipseIn:CGRect(x:-core,y:-core,width:core*2,height:core*2)),with:.color(.white.opacity(0.4+Double(punch)*0.6)))
    }
    /// Bars from the top and the bottom that slam with the beat. Strong hits tear the picture into
    /// shifted slices with split colours.
    func glitch(_ context:GraphicsContext,_ size:CGSize,phase:Double) {
        let punch=kick,beat=recentBeats(0.5).first?.index ?? 0
        context.fill(Path(CGRect(origin:.zero,size:size)),with:.color(.white.opacity(Double(pow(punch,3))*0.45)))
        let count=28,gap:CGFloat=6,width=(size.width-gap*CGFloat(count+1))/CGFloat(count)
        func bars(_ c:GraphicsContext,_ color:Color,dx:CGFloat) {
            for i in 0..<count {
                let distance=abs(Double(i)-Double(count-1)/2)
                let h=size.height*min(0.5,0.04+energy(Double(i-count/2)*1.5)*0.3+punch*CGFloat(0.28-distance*0.012))
                let x=gap+CGFloat(i)*(width+gap)+dx
                c.fill(Path(roundedRect:CGRect(x:x,y:size.height-h,width:width,height:h),cornerRadius:2),with:.color(color))
                c.fill(Path(roundedRect:CGRect(x:x,y:0,width:width,height:h*0.6),cornerRadius:2),with:.color(color.opacity(0.7)))
            }
        }
        let slices=punch>0.3 ? 9:1,split=punch*14
        for slice in 0..<slices {
            var c=context
            let top=size.height*CGFloat(slice)/CGFloat(slices),height=size.height/CGFloat(slices)
            c.clip(to:Path(CGRect(x:0,y:top,width:size.width,height:height+1)))
            if slices>1 { c.translateBy(x:CGFloat(random(beat,slice)-0.5)*punch*size.width*0.12,y:0) }
            c.blendMode = .plusLighter
            bars(c,Color(red:1,green:0.1,blue:0.25).opacity(0.85),dx:-split)
            bars(c,Color(red:0.1,green:0.9,blue:1).opacity(0.6*Double(punch)),dx:split)
            bars(c,.white.opacity(0.35+Double(punch)*0.4),dx:0)
        }
    }
}
