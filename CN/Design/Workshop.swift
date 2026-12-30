// Run from Source with macOS Swift. Silent animations, drawn frame by frame. No network or imports of stock media.
import Foundation
import AVFoundation
import AppKit
import CoreVideo

let width=1152, height=648, fps=15, seconds=32
let colorSpace = CGColorSpace(name:CGColorSpace.sRGB)!
func rgb(_ n:Int)->NSColor { NSColor(srgbRed:CGFloat(n>>16)/255, green:CGFloat((n>>8)&255)/255, blue:CGFloat(n&255)/255,alpha:1) }
func make(_ slug:String, _ topic:String, _ captions:[(String,String)], _ shade:Int) throws {
    let file=URL(fileURLWithPath:"AIReading/Workshops/"+slug+".mp4")
    try FileManager.default.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
    if FileManager.default.fileExists(atPath:file.path) { try FileManager.default.removeItem(at:file) }
    let writer=try AVAssetWriter(outputURL:file,fileType:.mp4)
    let input=AVAssetWriterInput(mediaType:.video,outputSettings:[AVVideoCodecKey:AVVideoCodecType.h264,
        AVVideoWidthKey:width, AVVideoHeightKey:height,
        AVVideoCompressionPropertiesKey:[AVVideoAverageBitRateKey:480000,AVVideoMaxKeyFrameIntervalKey:fps*2]])
    let sink=AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:input,sourcePixelBufferAttributes:[
        kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String:width,kCVPixelBufferHeightKey as String:height,
        kCVPixelBufferCGBitmapContextCompatibilityKey as String:true])
    writer.add(input)
    precondition(writer.startWriting())
    writer.startSession(atSourceTime:.zero)
    for frame in 0..<(seconds*fps) {
        while !input.isReadyForMoreMediaData {
            precondition(writer.status == .writing)
            Thread.sleep(forTimeInterval:0.003)
        }
        autoreleasepool {
            var px:CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil,sink.pixelBufferPool!,&px)
            let pixel=px!
            CVPixelBufferLockBaseAddress(pixel,[])
            let c=CGContext(data:CVPixelBufferGetBaseAddress(pixel),width:width,height:height,bitsPerComponent:8,bytesPerRow:CVPixelBufferGetBytesPerRow(pixel),space:colorSpace, bitmapInfo:CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current=NSGraphicsContext(cgContext:c,flipped:false)
            func rect(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat, _ r:CGFloat,_ tint:Int) {
                c.addPath(CGPath(roundedRect:CGRect(x:x,y:y,width:w,height:h),cornerWidth:r,cornerHeight:r,transform:nil)); c.setFillColor(rgb(tint).cgColor);c.fillPath()
            }
            func label(_ text:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ tint:Int,_ bold:Bool=true) {
                let font=NSFont.systemFont(ofSize:size,weight:bold ? .semibold : .regular)
                let attrs:[NSAttributedString.Key:Any]=[.font:font,.foregroundColor:rgb(tint)]
                precondition(x+text.size(withAttributes:attrs).width < 1148,text)
                text.draw(at:NSPoint(x:x,y:y),withAttributes:attrs)
            }
            let t=CGFloat(frame)/CGFloat(fps), scene=Int(t)/8
            let raw=(t-CGFloat(scene*8))/8
            let stage=min(1,max(0,raw*2.6))
            let p=stage*stage*(3-2*stage)
            let deep=0x1E2A3A,soft=0x697280, light=0xFFF9EF, line=0xEAE3D7
            rect(0,0,1152,648,0,light)
            rect(58,542,157,54,27,shade)
            label("拾读微课",82,550,27,0xFFFFFF)
            label(topic,240,548,30,deep)
            label("0\(scene+1) / 04",963,550,27,shade)
            rect(58,145,1036,352,34,0xFFFFFF)
            label(captions[scene].0,100,409,42,deep)
            if slug=="window" {
                let text=["指令","提问","例子","资料","新问题","回答"]
                let first=[0,0,1,0][scene]
                let before=[0,2,4,0][scene]
                let after=[2,4,5,4][scene]
                let slots=CGFloat(before)+p*CGFloat(after-before)
                let start=CGFloat(first)*p
                rect(102+157*start,232,624,119,21,shade)
                rect(107+157*start,237,614,109,17,0xFFFFFF)
                for i in 0..<6 {
                    let pos=CGFloat(i), xi=116+157*pos
                    let active=slots>pos+0.2
                    let tagged=scene==2 && i==0 && p>0.72
                    let fadeIn=min(1,max(0,slots-pos))
                    rect(xi,250,125,83,15,active && !tagged ? shade:line)
                    let word=scene==3 ? ["指令","摘要","问题","留白","资料","回答"][i] : text[i]
                    label(word,xi+(word.count==2 ? 32:17),269-(1-fadeIn)*8,30,active && !tagged ? 0xFFFFFF : soft)
                }
                label(["一次处理的内容","上下文逐渐变长","超出范围时可能发生裁剪","整理上下文，给输出留空间"][scene],115,175,24,soft,false)
            } else {
                let cells=[["年报","手册","周报"],["年报","手册","周报"],["手册","周报","年报"],["手册","周报","年报"]][scene]
                rect(112,249,209,92,24,shade)
                label("如何备份？",139,273,31,0xFFFFFF)
                for i in 0..<3 {
                    let y=CGFloat(350-i*75)
                    let hit=scene>=2 ? i==0 : i==1 && scene>0
                    rect(482,y-24,190,60,16,hit ? shade : line)
                    label(cells[i],548,y-15,28,hit ? 0xFFFFFF : soft)
                    if scene<2 || i==0 {
                        let a=CGFloat(315),b=CGFloat(482)
                        let q=min(1,max(0,(raw-0.08*CGFloat(i))*1.45))
                        rect(a+(b-a)*q,290+(y-290)*q,13,13,6,shade)
                    }
                }
                rect(837,225,190,140,20,scene>=2 ? deep : line)
                for i in 0..<3 { rect(858,320-CGFloat(i)*28,(i==2 ? 92:146)*(scene>=2 ? p:1),10,5,scene>=2 ? 0xFFEDCB:0xD7D0C5) }
                if scene==3 { label("手册 § 3",867,230,23,0xFFFFFF) }
                if scene>=2 { rect(685+141*p,350-52*p,15,15,7,shade) }
                label("提问",172,171,23,soft,false); label("资料库",542,171,23,soft,false); label("回答草稿",881,171,23,soft,false)
            }
            label(captions[scene].1,66,64,33,deep,false)
            rect(60,30,1032,8,4,line); rect(60,30,1032*t/CGFloat(seconds),8,4,shade)
            NSGraphicsContext.restoreGraphicsState()
            CVPixelBufferUnlockBaseAddress(pixel,[])
            precondition(sink.append(pixel,withPresentationTime:CMTime(value:Int64(frame),timescale:Int32(fps))))
        }
    }
    input.markAsFinished()
    let done=DispatchSemaphore(value:0)
    writer.finishWriting { done.signal() }
    done.wait()
    precondition(writer.status == .completed)
    print(slug,file.lastPathComponent)
}
try make("window","大模型的上下文窗口",[
    ("模型能同时看到多少内容？","把窗口想成一张桌子，提问和指令都要占位置。"),
    ("每次加入资料，都会用掉空间","模型按词元计量输入，词元数和字数并不总相同。"),
    ("如果桌子已经摆满了","不同应用可能截断、压缩旧消息，或要求缩短输入。"),
    ("先保留任务，再压缩背景","把关键条件写进新问题，核对摘要，并为回答预留空间。")
],0xC03C2C)
try make("retrieve","检索增强生成",[
    ("先把问题交给检索器","例子里，问题是如何备份。检索器从资料库找相关片段。"),
    ("按相关程度挑选资料","产品手册很相关，但还要确认它适用于当前版本。"),
    ("给模型看问题和片段","模型据此起草回答。检索能提供线索，仍可能遗漏条件。"),
    ("沿引用回到原文","找到手册第三节，逐条确认操作前提和注意事项。")
],0x20635D)
