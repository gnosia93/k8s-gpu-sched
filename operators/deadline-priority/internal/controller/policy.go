package controller

import "time"

// Policy는 남은 시간으로 원하는 우선순위(Kueue WorkloadPriorityClass 이름)를 정한다.
//
//	남은 시간 <= HighWithin   : HighClass
//	남은 시간 <= NormalWithin : NormalClass
//	그 외                     : 바꾸지 않음(사용자가 정한 값 유지)
type Policy struct {
	HighWithin   time.Duration
	NormalWithin time.Duration
	HighClass    string
	NormalClass  string
}

// Desired는 남은 시간 left에서 원하는 우선순위 이름을 돌려준다. 바꿀 필요가 없으면 ok=false.
// 마감이 이미 지났어도(left < 0) HighClass다. 늦은 Job을 버리지 않고 가장 먼저 돌린다.
func (p Policy) Desired(left time.Duration) (class string, ok bool) {
	switch {
	case left <= p.HighWithin:
		return p.HighClass, true
	case left <= p.NormalWithin:
		return p.NormalClass, true
	default:
		return "", false
	}
}

// NextCheck는 다음 단계 경계까지 남은 시간이다. 더 올릴 단계가 없으면 0.
// controller는 이 시간 뒤에 같은 Job을 다시 reconcile하도록 예약한다(polling 대신).
func (p Policy) NextCheck(left time.Duration) time.Duration {
	switch {
	case left > p.NormalWithin:
		return left - p.NormalWithin
	case left > p.HighWithin:
		return left - p.HighWithin
	default:
		return 0
	}
}
