import Foundation
import CoreGraphics

// Brush behaviour follows the saved FountainPen, Marker3 and Marker4 profiles
// described by twangodev/sdocx (ink/fountain.rs, marker3.rs and marker4.rs).
// We retain vector contours rather than building a per-resolution stamp bitmap.
struct PenTip {
    enum Kind {
        case fountain, roundMarker, broadMarker, other
    }
    let kind: Kind
    let diameter: CGFloat
    let fixed: CGFloat?
    let tool: Int
    let threshold: CGFloat

    var isMarker: Bool { kind == .roundMarker || kind == .broadMarker }

    init(name: String, upper: Bool, diameter: Double, fixed: Double?, tool: Int, threshold: Double) {
        switch name.lowercased() {
        case "marker4","straighthighlighter": kind = .broadMarker
        case "marker","marker2","marker3","straightmarker","highlighter": kind = .roundMarker
        case "fountainpen","montblancfountainpen": kind = .fountain
        default: kind = upper ? .roundMarker : .other
        }
        self.diameter = min(800,max(0.4,diameter))
        self.fixed = fixed.flatMap { (0.01...1024).contains($0) ? $0 : nil }
        self.tool = tool
        self.threshold = min(1000,max(0,threshold))
    }

    var markerWidth: CGFloat {
        if let fixed {return fixed}
        return kind == .broadMarker ? max(1, floor(diameter) * 0.99) : floor(diameter) + 1
    }

    struct Sample {
        var point: CGPoint
        var width: CGFloat
        func mid(_ other:Sample)->Sample {
            Sample(point:CGPoint(x:(point.x+other.point.x)/2, y:(point.y+other.point.y)/2), width:(width+other.width)/2)
        }
    }

    // Keep stroke endpoints, resample only where the pen travelled, and carry
    // the dynamics in the same coordinate system as the original canvas.
    func profile(points:[CGPoint],pressure:[Double],tilt:[Double],times:[Int])->[Sample] {
        guard let first=points.first,let last=points.last else{return []}
        let size=diameter
        func force(_ i:Int)->CGFloat {
            if kind == .fountain && tool != 2 {return 0.5}
            return max(0,min(1,pressure[i]))
        }
        if points.count==1 {
            return [Sample(point:first,width:fixed ?? (size * (kind == .fountain ? 0.5 : (0.28+0.72*force(0)))))]
        }
        if kind != .fountain || fixed != nil {
            return points.indices.map { i in Sample(point:points[i],width:fixed ?? size * (0.30 + 0.70 * force(i))) }
        }
        var previous=first, before=first, far=first
        var farDistance=0.0
        var shortMove=false
        var slopes=[Double]()
        var widths=[Double]()
        var anchors=[CGPoint]()
        var time=[Int]()
        let start=max(0.2,0.5*size*force(0))
        widths.append(start);anchors.append(first);time.append(times[0])
        var previousWidth=start
        for i in 1..<(points.count-1) {
            let p=points[i],dx=p.x-previous.x,dy=p.y-previous.y
            let d=hypot(dx,dy)
            if d<0.0001 {continue}
            let ax=previous.x-before.x, ay=previous.y-before.y
            let turn=farDistance>0 && d>threshold/5 && dx*ax+dy*ay < d*hypot(ax,ay)*0.865
            let back=farDistance>threshold/5 && hypot(p.x-far.x,p.y-far.y)>threshold/5 &&
                (p.x-far.x)*(far.x-previous.x)+(p.y-far.y)*(far.y-previous.y)<0
            var skip=d<=threshold && !turn && !back
            if !skip {
                shortMove = d < (tool==1 ? 50:5) ? !shortMove : true
                skip = !shortMove
            }
            if skip {
                if d>farDistance {farDistance=d; far=p}
                continue
            }
            let slope=dy/d
            if slopes.isEmpty { slopes=[slope,slope,slope] }
            else { slopes[0]=slopes[1];slopes[1]=slopes[2];slopes[2]=slope }
            let r=(slopes[0]+slopes[1]+slopes[2])/3
            let radians=tool==2 ? (tilt.isEmpty ? 0:tilt[i]) : 0.8
            let t=max(0,min(60,radians*180/Double.pi-15))/20
            let f=force(i)
            let base=size*(1.0/3.0+0.5*f+0.25*t)
            let goal=base*(0.5+0.4*r)
            let step=r>0 ? size*0.25:size*0.5
            let bounded=max(previousWidth-step,min(previousWidth+step,goal))
            let w=max(size/3.0,0.7*f*size,bounded)
            widths.append(w);anchors.append(p);time.append(times[i]);previousWidth=w
            before=previous;previous=p;farDistance=0;far=p
        }
        if anchors.count==1 {
            let d=hypot(first.x-last.x,first.y-last.y)
            if d<=0.1 {return [Sample(point:first,width:size*0.5)]}
            let end=max(size/3,size*0.7*force(points.count-1))
            return [Sample(point:first,width:max(start,size*0.33)),Sample(point:last,width:end)]
        }
        // Width changes are smoothed separately from the path. Match pressure
        // history only to distinct pen timestamps, including repeated events.
        var unique=[Int](),indices=[Int]()
        for i in time.indices {
            if unique.isEmpty || time[unique.last!]<time[i]{unique.append(i)}
            indices.append(unique.count-1)
        }
        var filtered=[start]
        let stylus=tool==2
        for i in 1..<unique.count {
            let end=min(unique.count,i+min(i,stylus ? 3:1))
            var sum=0.0
            for j in i..<end {sum+=widths[unique[j]]}
            let avg=sum/Double(end-i)
            let v=i>(stylus ? 9:3) ? filtered[i-1]*0.85+avg*0.15 : avg
            filtered.append(v)
        }
        var path=[Sample(point:first,width:start)]
        path.reserveCapacity(anchors.count*2+1)
        var a=first, wa=start
        for i in 1...anchors.count {
            let c=anchors[i-1]
            let b=i==anchors.count ? last:CGPoint(x:(c.x+anchors[i].x)*0.5,y:(c.y+anchors[i].y)*0.5)
            let wb=filtered[indices[min(i,anchors.count-1)]]
            // Quadratic through midpoints; split high curvature segments only.
            let bend=hypot(a.x+b.x-2*c.x,a.y+b.y-2*c.y)
            let parts=min(10,max(1,Int(ceil(sqrt(bend/1.1)))))
            for part in 1...parts {
                let t=Double(part)/Double(parts),s=1-t
                let x=s*s*a.x+2*s*t*c.x+t*t*b.x
                let y=s*s*a.y+2*s*t*c.y+t*t*b.y
                let p=CGPoint(x:x,y:y), q=path.last!.point
                if hypot(x-q.x,y-q.y)>0.075 {path.append(Sample(point:p,width:wa*s+wb*t))}
            }
            a=b;wa=wb
        }
        return path
    }
}

// Vary the width continuously along the path. Join both sides at sharp
// reversals with round caps. A single non-zero fill avoids seams and prevents
// semitransparent ink from accumulating at individual sample boundaries.
enum PenPainter {
    typealias S = PenTip.Sample
    static func draw(_ center:[S],in context:CGContext) {
        guard let first=center.first else{return}
        if center.count==1 {
            let d=max(0.2,first.width)
            context.fillEllipse(in:CGRect(x:first.point.x-d/2,y:first.point.y-d/2,width:d,height:d))
            return
        }
        let path=CGMutablePath()
        var left=[CGPoint](),right=[CGPoint]()
        left.reserveCapacity(center.count);right.reserveCapacity(center.count)
        func append(_ s:S,_ nx:Double,_ ny:Double){
            let half=s.width*0.5,dx=nx*half,dy=ny*half
            left.append(CGPoint(x:s.point.x+dx,y:s.point.y+dy))
            right.append(CGPoint(x:s.point.x-dx,y:s.point.y-dy))
        }
        func seal(_ start:S,_ end:S){
            guard left.count>1 else{return}
            path.move(to:left[0])
            for p in left.dropFirst(){path.addLine(to:p)}
            let finish=left.last!
            let a=atan2(finish.y-end.point.y,finish.x-end.point.x)
            path.addArc(center:end.point,radius:end.width*0.5,startAngle:a,endAngle:a - .pi,clockwise:true)
            for p in right.reversed().dropFirst(){path.addLine(to:p)}
            let b=atan2(right[0].y-start.point.y,right[0].x-start.point.x)
            path.addArc(center:start.point,radius:start.width*0.5,startAngle:b,endAngle:b - .pi,clockwise:true)
            path.closeSubpath()
            left.removeAll(keepingCapacity:true);right.removeAll(keepingCapacity:true)
        }
        var start=first, prev=first,nx=0.0,ny=0.0
        for p in center.dropFirst(){
            let dx=p.point.x-prev.point.x,dy=p.point.y-prev.point.y,d=hypot(dx,dy)
            if d<0.01{continue}
            let x = -dy/d, y=dx/d
            let dot=x*nx+y*ny
            if left.isEmpty {append(prev,x,y)}
            else if dot < 0.1 {
                append(prev,nx,ny);seal(start,prev);start=prev;append(prev,x,y)
            }else{
                let denom=max(1.5,1+dot)
                append(prev,(nx+x)/denom,(ny+y)/denom)
            }
            nx=x;ny=y;prev=p
        }
        if left.isEmpty {draw([first],in:context);return}
        append(prev,nx,ny)
        seal(start,prev)
        context.addPath(path);context.fillPath(using:.winding)
    }

    static func mark(_ points:[CGPoint],tip:PenTip,in context:CGContext) {
        guard let a=points.first,let b=points.last else{return}
        let w=tip.markerWidth
        let square = tip.kind == .broadMarker
        // A straight broad marker sweeps a rounded rectangular nib along
        // the segment, with the same footprint at both ends.
        if square {
            let dx=b.x-a.x, dy=b.y-a.y
            let length=hypot(dx,dy)
            let straight=points.allSatisfy { p in
                let u=p.x-a.x, v=p.y-a.y
                let distance=u*dx+v*dy
                if length<0.001 {return hypot(u,v)<0.001}
                return abs(u*dy-v*dx)<0.15*length && distance >= -0.15*length && distance <= length*(length+0.15)
            }
            if straight {
                let nib=0.77*(w+0.99)
                let rect=CGRect(x:-nib/2,y:-w/2,width:length+nib,height:w)
                context.saveGState()
                context.translateBy(x:a.x,y:a.y)
                if length>0 {context.rotate(by:atan2(dy,dx))}
                context.beginPath()
                context.addPath(CGPath(roundedRect:rect,cornerWidth:nib/4,cornerHeight:w/4,transform:nil))
                context.fillPath()
                context.restoreGState()
                return
            }
            // Broad freehand marks often have hundreds of repeated points at
            // the ends. Ignore subpixel jitter instead of letting the final
            // tangent set the orientation of an entire square end cap.
            let ux=dx/max(length,0.001), uy=dy/max(length,0.001)
            var track = [CGPoint.zero]
            for p in points.dropFirst() {
                let x=p.x-a.x, y=p.y-a.y
                let q=CGPoint(x:x*ux+y*uy, y:y*ux-x*uy)
                let last=track.last!
                if hypot(q.x-last.x,q.y-last.y)>=2 {track.append(q)}
            }
            if length>2, track.allSatisfy({abs($0.y)<w*0.45}),
               zip(track,track.dropFirst()).allSatisfy({$1.x >= $0.x - 1}) {
                let h=w/2, end=0.385*(w+0.99), corner=end/2
                let band=CGMutablePath()
                band.move(to:CGPoint(x:-corner,y:-h))
                for q in track { band.addLine(to:CGPoint(x:q.x,y:q.y-h)) }
                band.addLine(to:CGPoint(x:length+corner,y:-h))
                band.addQuadCurve(to:CGPoint(x:length+end,y:-h/2),control:CGPoint(x:length+end,y:-h))
                band.addLine(to:CGPoint(x:length+end,y:h/2))
                band.addQuadCurve(to:CGPoint(x:length+corner,y:h),control:CGPoint(x:length+end,y:h))
                for q in track.reversed() { band.addLine(to:CGPoint(x:q.x,y:q.y+h)) }
                band.addLine(to:CGPoint(x:-corner,y:h))
                band.addQuadCurve(to:CGPoint(x:-end,y:h/2),control:CGPoint(x:-end,y:h))
                band.addLine(to:CGPoint(x:-end,y:-h/2))
                band.addQuadCurve(to:CGPoint(x:-corner,y:-h),control:CGPoint(x:-end,y:-h))
                band.closeSubpath()
                context.saveGState()
                context.translateBy(x:a.x,y:a.y)
                context.rotate(by:atan2(dy,dx))
                context.beginPath();context.addPath(band);context.fillPath()
                context.restoreGState()
                return
            }
        }
        context.setLineWidth(w)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        if points.allSatisfy({ $0 == a }) {
            let rect=CGRect(x:a.x-w/2,y:a.y-w/2,width:w,height:w)
            if square {context.fill(rect)}else{context.fillEllipse(in:rect)}
            return
        }
        context.beginPath();context.move(to:a)
        if points.count>2 {
            for i in 1..<(points.count-1) {
                let p=points[i], q=points[i+1]
                context.addQuadCurve(to:CGPoint(x:(p.x+q.x)*0.5,y:(p.y+q.y)*0.5),control:p)
            }
        }
        context.addLine(to:b);context.strokePath()
    }
}
