import AppKit

@_silgen_name("fetch_create_squad")
private func newGame(_ count:Int32,_ seed:UInt32,_ xy:UnsafePointer<Double>,_ sizes:UnsafePointer<Double>)->OpaquePointer
@_silgen_name("fetch_destroy")
private func releaseGame(_ state:OpaquePointer)
@_silgen_name("fetch_step")
private func sampleGame(_ game:OpaquePointer,_ dt:Double,_ x:Double,_ y:Double,
                        _ w:Double,_ h:Double,_ zoom:Double,_ out:UnsafeMutablePointer<Double>)

// The fetch engine steers continuously. Use one angle for both windows,
// including position ticks between two painted poses.
private struct CarryTurn {
    private var angle:Double?
    private var target=0.0
    mutating func sample(_ pose:Pose,seat:Pet,dt:Double)->Pose {
        guard pose.carrier, Portraits.isExpanded(seat,custom:PhotoPet.custom(for:seat)),
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            angle=nil
            return pose
        }
        let side=sin(pose.heading)
        if angle==nil || abs(side)>0.08 {target=side>0 ? 7:-7}
        let prior=angle ?? target
        let distance=min(0.09,max(0,dt))/(PhotoMotion.turnStep*PhotoTempo.current.factor)
        let next=prior+max(-distance,min(distance,target-prior))
        angle=next
        var result=pose
        result.carryTurn=next
        return result
    }
}

final class FetchGame {
    let visible:CGRect
    private let state:OpaquePointer
    private let pets:[Pet]
    private var frame: [Double]
    private var carryTurns:[CarryTurn]
    private let ballOffset: Int
    private func participant(_ value: Double) -> Pet? {
        let index = Int(value)
        return pets.indices.contains(index) ? pets[index] : nil
    }
    var phase:Int {Int(frame[ballOffset+7])}
    var carrier:Pet? {participant(frame[ballOffset+5])}
    var contenders:Int {Int(frame[ballOffset+8])}
    var stolen:Bool {frame[ballOffset+10]>0}
    init(pets:[Pet],positions:[CGPoint],visible:CGRect,seed:UInt32=UInt32.random(in:1 ... UInt32.max)){
        precondition(!pets.isEmpty && pets.count == positions.count)
        self.visible=visible
        self.pets=pets
        carryTurns=Array(repeating:CarryTurn(),count:pets.count)
        ballOffset=23*pets.count
        frame=Array(repeating:0,count:ballOffset+11)
        let xy=positions.flatMap {[Double($0.x-visible.minX),Double($0.y-visible.minY)]}
        state=newGame(Int32(pets.count),seed,xy,pets.map(\.ratio))
    }
    deinit {releaseGame(state)}
    func sample(dt:Double,cursor:CGPoint,zoom:Double)->(pets:[StagePet],toy:ToyFrame?,caught:Pet?) {
        sampleGame(state,dt,cursor.x-visible.minX,cursor.y-visible.minY,
                   visible.width,visible.height,zoom,&frame)
        let marks=pets.enumerated().map { index, pet -> StagePet in
            let row=index*23
            let i=row+2
            let pose=Pose(t:frame[i],walk:frame[i+1],stride:frame[i+2],nap:frame[i+3],
                          tap:frame[i+4],flip:frame[i+5],call:frame[i+6],look:frame[i+7],
                          both:frame[i+9]>0,heading:frame[i+8],stretch:frame[i+10],run:frame[i+11],
                          belly:frame[i+16],cuddle:frame[i+17],bat:frame[i+18],duck:frame[i+19],
                          watch:frame[i+20],typing:frame[i+12],pawL:frame[i+13],
                          pawR:frame[i+14],raised:frame[i+15],carrier:carrier==pet)
            let displayed=carryTurns[index].sample(pose,seat:pet,dt:dt)
            return StagePet(pet:pet,x:visible.minX+frame[row],up:visible.minY+frame[row+1],pose:displayed)
        }
        // ToyFrame is anchored at the shadow. The engine returns the projected ball center.
        var center=CGPoint(x:visible.minX+frame[ballOffset],y:visible.minY+frame[ballOffset+1])
        var scale=frame[ballOffset+2]
        if let holder=marks.first(where:{$0.pose.carrier}) {
            let mouth=PhotoMotion.mouth(holder.pet,holder.pose)
            let bite=min(1,max(0,(1-frame[ballOffset+2])/0.24))
            // The seat controls panel scale. The current actor controls the jaw.
            let dog=PhotoPet.custom(for:holder.pet)?.record.dog ?? holder.pet.dog
            if !dog {scale *= 1-0.15*bite}
            let blend=bite*zoom*holder.pet.ratio
            let margin=17*zoom*scale
            center.x=min(visible.maxX-margin,max(visible.minX+margin,center.x+mouth.x*blend))
            center.y=min(visible.maxY-margin,max(visible.minY+margin,center.y-mouth.y*blend))
        }
        let floor=CGPoint(x:center.x,y:center.y-frame[ballOffset+4])
        let ball=ToyFrame(kind:.ball,position:floor,angle:-frame[ballOffset+3],lift:frame[ballOffset+4]/zoom-16,
                          alpha:frame[ballOffset+9],scaleFactor:scale,shadow:min(1,frame[ballOffset+4]/(16*zoom)))
        return (marks,ball,participant(frame[ballOffset+6]))
    }
}
