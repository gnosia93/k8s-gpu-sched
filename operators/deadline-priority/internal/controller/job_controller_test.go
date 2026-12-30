package controller

import (
	"context"
	"testing"
	"time"

	batchv1 "k8s.io/api/batch/v1"
	corev1 "k8s.io/api/core/v1"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/apimachinery/pkg/apis/meta/v1/unstructured"
	"k8s.io/apimachinery/pkg/runtime"
	"k8s.io/apimachinery/pkg/types"
	clientgoscheme "k8s.io/client-go/kubernetes/scheme"
	"k8s.io/client-go/tools/events"
	ctrl "sigs.k8s.io/controller-runtime"
	"sigs.k8s.io/controller-runtime/pkg/client"
	"sigs.k8s.io/controller-runtime/pkg/client/fake"
)

var now = time.Date(2027, 1, 1, 0, 0, 0, 0, time.UTC)

var policy = Policy{HighWithin: 24 * time.Hour, NormalWithin: 72 * time.Hour, HighClass: "high", NormalClass: "normal"}

func TestPolicy(t *testing.T) {
	cases := []struct {
		left      time.Duration
		want      string
		ok        bool
		nextCheck time.Duration
	}{
		{120 * time.Hour, "", false, 48 * time.Hour},
		{72 * time.Hour, "normal", true, 48 * time.Hour},
		{30 * time.Hour, "normal", true, 6 * time.Hour},
		{5 * time.Minute, "high", true, 0},
		{-time.Hour, "high", true, 0},
	}
	for _, c := range cases {
		got, ok := policy.Desired(c.left)
		if got != c.want || ok != c.ok {
			t.Errorf("Desired(%s) = %q,%v, want %q,%v", c.left, got, ok, c.want, c.ok)
		}
		if n := policy.NextCheck(c.left); n != c.nextCheck {
			t.Errorf("NextCheck(%s) = %s, want %s", c.left, n, c.nextCheck)
		}
	}
}

func wpc(name string, value int64) *unstructured.Unstructured {
	u := &unstructured.Unstructured{Object: map[string]any{"value": value}}
	u.SetGroupVersionKind(WorkloadPriorityClassGVK)
	u.SetName(name)
	return u
}

func ns(name string, enabled bool) *corev1.Namespace {
	n := &corev1.Namespace{ObjectMeta: metav1.ObjectMeta{Name: name}}
	if enabled {
		n.Labels = map[string]string{LabelNamespaceEnabled: "true"}
	}
	return n
}

func job(namespace, name, prio, deadline string, ann map[string]string) *batchv1.Job {
	j := &batchv1.Job{ObjectMeta: metav1.ObjectMeta{Namespace: namespace, Name: name,
		Labels: map[string]string{}, Annotations: map[string]string{AnnDeadline: deadline}}}
	if prio != "" {
		j.Labels[LabelPriorityClass] = prio
	}
	for k, v := range ann {
		j.Annotations[k] = v
	}
	return j
}

func in(d time.Duration) string { return now.Add(d).Format(time.RFC3339) }

func setup(t *testing.T, maxHigh int, objs ...client.Object) (*JobReconciler, *events.FakeRecorder) {
	t.Helper()
	s := runtime.NewScheme()
	if err := clientgoscheme.AddToScheme(s); err != nil {
		t.Fatal(err)
	}
	base := []client.Object{wpc("low", 100), wpc("normal", 500), wpc("high", 1000), ns("team-a", true), ns("team-x", false)}
	c := fake.NewClientBuilder().WithScheme(s).WithObjects(append(base, objs...)...).Build()
	rec := events.NewFakeRecorder(10)
	return &JobReconciler{Client: c, APIReader: c, Recorder: rec, Policy: policy, RequireNamespaceLabel: true,
		MaxHighPerNamespace: maxHigh, Now: func() time.Time { return now }}, rec
}

func reconcile(t *testing.T, r *JobReconciler, namespace, name string) (ctrl.Result, *batchv1.Job) {
	t.Helper()
	key := types.NamespacedName{Namespace: namespace, Name: name}
	res, err := r.Reconcile(context.Background(), ctrl.Request{NamespacedName: key})
	if err != nil {
		t.Fatalf("Reconcile: %v", err)
	}
	var j batchv1.Job
	if err := r.Get(context.Background(), key, &j); err != nil {
		t.Fatal(err)
	}
	return res, &j
}

func TestReconcile(t *testing.T) {
	cases := []struct {
		name        string
		job         *batchv1.Job
		extra       []client.Object
		maxHigh     int
		wantPrio    string
		wantRequeue time.Duration
		wantEvent   string // event reason 앞부분, 빈 값이면 event 없음
	}{
		{"마감 5분 전: normal → high", job("team-a", "a", "normal", in(5*time.Minute), nil), nil, 0, "high", 0, "Normal PriorityRaised"},
		{"마감 48시간 전: low → normal, 24시간 뒤 다시", job("team-a", "a", "low", in(48*time.Hour), nil), nil, 0, "normal", 24 * time.Hour, "Normal PriorityRaised"},
		{"label 없음 → normal", job("team-a", "a", "", in(48*time.Hour), nil), nil, 0, "normal", 24 * time.Hour, "Normal PriorityRaised"},
		{"마감 5일 전: 그대로, 48시간 뒤 다시", job("team-a", "a", "normal", in(120*time.Hour), nil), nil, 0, "normal", 48 * time.Hour, ""},
		{"이미 높으면 내리지 않음", job("team-a", "a", "high", in(48*time.Hour), nil), nil, 0, "high", 24 * time.Hour, ""},
		{"모르는 우선순위는 건드리지 않음", job("team-a", "a", "urgent", in(time.Minute), nil), nil, 0, "urgent", 0, ""},
		{"namespace가 opt-in이 아니면 무시", job("team-x", "a", "normal", in(time.Minute), nil), nil, 0, "normal", 0, ""},
		{"형식 오류", job("team-a", "a", "normal", "2027-01-01 15:00", nil), nil, 0, "normal", 0, "Warning InvalidDeadline"},
		{"팀 한도(1)에 걸리면 기다림",
			job("team-a", "a", "normal", in(time.Minute), nil),
			[]client.Object{job("team-a", "other", "high", in(time.Hour), map[string]string{AnnRaisedTo: "high"})},
			1, "normal", retryOnLimit, "Warning NamespaceLimitReached"},
		{"자기 자신은 한도에 세지 않음(cache가 늦을 때)",
			job("team-a", "a", "normal", in(time.Minute), map[string]string{AnnRaisedTo: "high"}),
			nil, 1, "high", 0, "Normal PriorityRaised"},
		{"끝난 Job은 한도에 세지 않음",
			job("team-a", "a", "normal", in(time.Minute), nil),
			[]client.Object{func() client.Object {
				j := job("team-a", "done", "high", in(time.Hour), map[string]string{AnnRaisedTo: "high"})
				j.Status.Conditions = []batchv1.JobCondition{{Type: batchv1.JobComplete, Status: corev1.ConditionTrue}}
				return j
			}()},
			1, "high", 0, "Normal PriorityRaised"},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			r, rec := setup(t, c.maxHigh, append([]client.Object{c.job}, c.extra...)...)
			res, j := reconcile(t, r, c.job.Namespace, c.job.Name)
			if got := j.Labels[LabelPriorityClass]; got != c.wantPrio {
				t.Errorf("priority = %q, want %q", got, c.wantPrio)
			}
			if res.RequeueAfter != c.wantRequeue {
				t.Errorf("RequeueAfter = %s, want %s", res.RequeueAfter, c.wantRequeue)
			}
			select {
			case e := <-rec.Events:
				if c.wantEvent == "" || len(e) < len(c.wantEvent) || e[:len(c.wantEvent)] != c.wantEvent {
					t.Errorf("event = %q, want prefix %q", e, c.wantEvent)
				}
			default:
				if c.wantEvent != "" {
					t.Errorf("event 없음, want %q", c.wantEvent)
				}
			}
			if c.wantEvent == "Normal PriorityRaised" && j.Annotations[AnnRaisedTo] != c.wantPrio {
				t.Errorf("%s = %q, want %q", AnnRaisedTo, j.Annotations[AnnRaisedTo], c.wantPrio)
			}
		})
	}
}
