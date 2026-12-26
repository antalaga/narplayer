import SwiftUI
import AppKit
import CoreImage

/// How a photo or video is shown: turned, mirrored, brighter. Only the view changes, never the file.
struct Look:Equatable {
    /// Quarter turns clockwise, 0 to 3. The mirror comes after the turn.
    var turns=0
    var flip=false
    /// -1 to 1; 0 is the picture as it is.
    var brightness=0.0,contrast=0.0,colour=0.0

    var sideways:Bool { turns%2 != 0 }
    /// A quarter turn as seen on screen, also when the picture is mirrored.
    mutating func rotate(clockwise:Bool) { turns=(turns+(clockwise != flip ? 1:3))%4 }

    /// Core Image filters for the view's layer. None when nothing changed, so the picture (and HDR) stays untouched.
    var filters:[CIFilter] {
        var list:[CIFilter]=[]
        // A gamma curve lifts the dark parts and keeps white and black where they are.
        if brightness != 0,let gamma=CIFilter(name:"CIGammaAdjust",parameters:["inputPower":pow(2,-brightness*1.2)]) { list.append(gamma) }
        if contrast != 0 || colour != 0,let tone=CIFilter(name:"CIColorControls",parameters:[kCIInputContrastKey:1+contrast*0.4,kCIInputSaturationKey:1+colour,kCIInputBrightnessKey:0]) { list.append(tone) }
        return list
    }
    func apply(to image:CIImage)->CIImage {
        let turned:CIImage
        switch turns { case 1:turned=image.oriented(.right);case 2:turned=image.oriented(.down);case 3:turned=image.oriented(.left);default:turned=image }
        return flip ? turned.oriented(.upMirrored):turned
    }
}

/// Basic changes to the picture on screen, in a panel that comes down from the top of the window.
struct AdjustPanel:View {
    @ObservedObject var model:PlayerModel
    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:8) {
                Text("Adjust").font(.system(size:13,weight:.semibold))
                Text("Your file stays as it is.").font(.system(size:11)).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength:0)
                Button("Reset") { model.look=Look() }.controlSize(.small).disabled(model.look == Look())
                    .modifier(TrailingButton(symbol:"xmark",help:"Close Adjust") { model.adjustShown=false })
            }.padding(.horizontal,12).padding(.vertical,8)
            Divider()
            HStack(spacing:14) {
                HStack(spacing:2) {
                    button("rotate.left","Rotate left (⇧R)") { model.rotate(clockwise:false) }
                    button("rotate.right","Rotate right (R)") { model.rotate(clockwise:true) }
                    button("arrow.left.and.right.righttriangle.left.righttriangle.right","Mirror") { model.look.flip.toggle() }
                }
                slider("Brightness","sun.max",$model.look.brightness)
                slider("Contrast","circle.lefthalf.filled",$model.look.contrast)
                slider("Colour","drop.halffull",$model.look.colour)
            }.padding(.horizontal,12).padding(.vertical,10).disabled(!model.canZoom)
        }.foregroundStyle(.primary)
    }
    private func button(_ symbol:String,_ help:String,action:@escaping ()->Void)->some View {
        Button(action:action) { Image(systemName:symbol).font(.system(size:14,weight:.semibold)).frame(width:32,height:30) }
            .buttonStyle(PlayerButtonStyle()).help(help).accessibilityLabel(help)
    }
    private func slider(_ name:String,_ symbol:String,_ value:Binding<Double>)->some View {
        VStack(spacing:2) {
            HStack(spacing:4) { Image(systemName:symbol).font(.system(size:10));Text(verbatim:name).font(.system(size:11)) }.foregroundStyle(.secondary)
            // Near the middle the slider settles on 0, so it is easy to go back to the picture as it is.
            Slider(value:Binding(get:{ value.wrappedValue },set:{ value.wrappedValue=abs($0)<0.04 ? 0:$0 }),in:-1...1).controlSize(.small).accessibilityLabel(name)
        }.frame(maxWidth:.infinity)
    }
}
