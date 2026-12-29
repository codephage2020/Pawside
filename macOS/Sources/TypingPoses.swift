import Foundation

enum TypingPoses {
    private static func ease(_ x:Double)->Double {
        let u=min(1,max(0,x))
        return u*u*(3-2*u)
    }

    static func watch(_ pet:Pet, time:Double, toward:Double, interest:Double, seed:Double, age:Double)->Pose {
        // Keep the feet planted. Turn the muzzle first, then dip toward the keys.
        let notice=ease((age-0.16*seed)/0.31)
        let phase=age*(1.08+0.54*seed)+seed*2 * .pi
        let peek=ease((sin(phase)-0.28)/0.72)
        let tilt=ease((cos(phase*0.67)-0.34)/0.66)
        let focus=notice*(0.48+0.52*interest)
        var p=Pose(t:time,heading:toward*(0.67+0.23*seed))
        p.watch=toward*(0.26+0.51*focus+0.18*peek)
        p.look=toward*(0.045+notice*(0.23*tilt-0.16*peek))
        p.duck=0
        return p
    }

    static func rest(_ pet:Pet, time:Double, toward:Double, seed:Double, age:Double)->Pose {
        // Fold the paws and close the eyes before the first sleepy breath.
        let settle=ease((age-0.18*seed)/(pet.dog ? 0.79:0.65))
        var p=Pose(t:time,nap:settle,heading:toward*(0.85+0.39*seed))
        p.watch=toward*(0.38-0.78*settle)
        p.look=0.085*settle-toward*(0.08+0.06*seed)
        p.sleepMark=ease((age-0.79-0.36*seed)/0.52)*(0.63+0.25*sin(time*2.1))
        return p
    }
}
