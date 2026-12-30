// Package controller는 batch/v1 Job의 마감 시각(annotation)을 보고
// Kueue 우선순위(label kueue.x-k8s.io/priority-class)를 올리는 controller다.
package controller

import (
	"context"
	"fmt"
	"math"
	"time"

	batchv1 "k8s.io/api/batch/v1"
	corev1 "k8s.io/api/core/v1"
	apierrors "k8s.io/apimachinery/pkg/api/errors"
	"k8s.io/apimachinery/pkg/apis/meta/v1/unstructured"
	"k8s.io/apimachinery/pkg/runtime/schema"
	"k8s.io/apimachinery/pkg/types"
	"k8s.io/client-go/tools/events"
	ctrl "sigs.k8s.io/controller-runtime"
	"sigs.k8s.io/controller-runtime/pkg/builder"
	"sigs.k8s.io/controller-runtime/pkg/client"
	"sigs.k8s.io/controller-runtime/pkg/log"
	"sigs.k8s.io/controller-runtime/pkg/predicate"
)

const (
	// AnnDeadline: 사용자가 Job에 적는 마감 시각(RFC 3339). 예: "2027-01-02T15:00:00Z"
	AnnDeadline = "example.com/deadline"
	// LabelPriorityClass: Kueue가 Workload 우선순위로 읽는 Job label
	LabelPriorityClass = "kueue.x-k8s.io/priority-class"
	// AnnRaisedTo, AnnRaisedAt: controller가 올렸다는 기록. 팀별 한도를 셀 때 쓴다
	AnnRaisedTo = "deadline-priority.example.com/raised-to"
	AnnRaisedAt = "deadline-priority.example.com/raised-at"
	// LabelNamespaceEnabled: RequireNamespaceLabel이 켜져 있으면 이 label이 "true"인 namespace만 처리한다
	LabelNamespaceEnabled = "deadline-priority.example.com/enabled"
)

// WorkloadPriorityClassGVK: Kueue v0.21의 WorkloadPriorityClass. Kueue Go module에 의존하지 않으려고 unstructured로 읽는다.
var WorkloadPriorityClassGVK = schema.GroupVersionKind{Group: "kueue.x-k8s.io", Version: "v1beta2", Kind: "WorkloadPriorityClass"}

// JobReconciler는 Job 하나를 보고 우선순위를 올릴지 정한다.
type JobReconciler struct {
	client.Client
	// APIReader: 팀 한도를 셀 때 cache를 거치지 않고 API server에서 바로 읽는다.
	// 방금 올린 Job이 cache에 아직 반영되지 않아 한도를 넘기는 것을 막는다. nil이면 Client(cache)를 쓴다
	APIReader client.Reader
	Recorder  events.EventRecorder
	Policy    Policy

	// RequireNamespaceLabel: true면 namespace label deadline-priority.example.com/enabled=true인 곳의 Job만 처리
	RequireNamespaceLabel bool
	// MaxHighPerNamespace: namespace(팀)마다 controller가 HighClass로 올린, 아직 안 끝난 Job의 최대 수. 0이면 제한 없음
	MaxHighPerNamespace int

	// Now: 테스트에서 시각을 고정하려고 둔다. nil이면 time.Now
	Now func() time.Time
}

const (
	retryOnLimit   = time.Minute     // 팀별 한도에 걸렸을 때 다시 볼 간격
	retryOnMissing = 5 * time.Minute // WorkloadPriorityClass가 없을 때 다시 볼 간격
)

func (r *JobReconciler) now() time.Time {
	if r.Now != nil {
		return r.Now()
	}
	return time.Now()
}

// Reconcile은 Job을 읽고, 마감까지 남은 시간에 맞는 우선순위가 지금보다 높을 때만 label을 바꾼다.
// 다음 단계 경계 시각에 다시 불리도록 RequeueAfter를 돌려준다.
func (r *JobReconciler) Reconcile(ctx context.Context, req ctrl.Request) (ctrl.Result, error) {
	logger := log.FromContext(ctx)

	var job batchv1.Job
	if err := r.Get(ctx, req.NamespacedName, &job); err != nil {
		return ctrl.Result{}, client.IgnoreNotFound(err)
	}
	raw, ok := job.Annotations[AnnDeadline]
	if !ok || isFinished(&job) {
		return ctrl.Result{}, nil
	}

	if r.RequireNamespaceLabel {
		var ns corev1.Namespace
		if err := r.Get(ctx, types.NamespacedName{Name: job.Namespace}, &ns); err != nil {
			return ctrl.Result{}, client.IgnoreNotFound(err)
		}
		if ns.Labels[LabelNamespaceEnabled] != "true" {
			return ctrl.Result{}, nil
		}
	}

	deadline, err := time.Parse(time.RFC3339, raw)
	if err != nil {
		// 사용자 입력 오류: 다시 시도해도 같으므로 event만 남기고 끝낸다(annotation이 바뀌면 다시 불린다)
		r.Recorder.Eventf(&job, nil, corev1.EventTypeWarning, "InvalidDeadline", "Validate",
			"%s 값 %q는 RFC 3339 형식이 아닙니다: %v", AnnDeadline, raw, err)
		return ctrl.Result{}, nil
	}

	left := deadline.Sub(r.now())
	next := ctrl.Result{RequeueAfter: r.Policy.NextCheck(left)}
	want, ok := r.Policy.Desired(left)
	if !ok {
		return next, nil
	}
	cur := job.Labels[LabelPriorityClass]
	if cur == want {
		return next, nil
	}

	wantVal, err := r.priorityValue(ctx, want)
	if apierrors.IsNotFound(err) {
		r.Recorder.Eventf(&job, nil, corev1.EventTypeWarning, "PriorityClassNotFound", "RaisePriority",
			"WorkloadPriorityClass %q가 없습니다", want)
		return ctrl.Result{RequeueAfter: retryOnMissing}, nil
	} else if err != nil {
		return ctrl.Result{}, err
	}
	curVal := int64(math.MinInt64) // label이 없으면 어떤 값보다도 낮게 본다
	if cur != "" {
		v, err := r.priorityValue(ctx, cur)
		switch {
		case err == nil:
			curVal = v
		case apierrors.IsNotFound(err):
			// 모르는 이름이면 사용자가 일부러 정한 값일 수 있으니 건드리지 않는다
			logger.Info("현재 WorkloadPriorityClass가 없어 건너뜀", "job", req.NamespacedName, "current", cur)
			return next, nil
		default:
			return ctrl.Result{}, err
		}
	}
	if wantVal <= curVal { // 올리기만 하고 내리지 않는다
		return next, nil
	}

	if want == r.Policy.HighClass && r.MaxHighPerNamespace > 0 {
		n, err := r.countRaisedHigh(ctx, job.Namespace, job.Name)
		if err != nil {
			return ctrl.Result{}, err
		}
		if n >= r.MaxHighPerNamespace {
			r.Recorder.Eventf(&job, nil, corev1.EventTypeWarning, "NamespaceLimitReached", "RaisePriority",
				"namespace %s에서 %s로 올린 Job이 이미 %d개(한도 %d)라 기다립니다", job.Namespace, want, n, r.MaxHighPerNamespace)
			return ctrl.Result{RequeueAfter: retryOnLimit}, nil
		}
	}

	// optimistic lock: cache의 Job이 오래된 것이면 conflict로 실패하고, 최신 Job으로 다시 reconcile된다
	patch := client.MergeFromWithOptions(job.DeepCopy(), client.MergeFromWithOptimisticLock{})
	if job.Labels == nil {
		job.Labels = map[string]string{}
	}
	job.Labels[LabelPriorityClass] = want
	job.Annotations[AnnRaisedTo] = want
	job.Annotations[AnnRaisedAt] = r.now().UTC().Format(time.RFC3339)
	if err := r.Patch(ctx, &job, patch); err != nil {
		return ctrl.Result{}, err // conflict도 error로 돌려주면 rate limit을 거쳐 최신 Job으로 다시 reconcile된다
	}
	from := cur
	if from == "" {
		from = "(없음)"
	}
	r.Recorder.Eventf(&job, nil, corev1.EventTypeNormal, "PriorityRaised", "RaisePriority",
		"마감까지 %s 남아 우선순위를 %s → %s로 올렸습니다", left.Round(time.Second), from, want)
	logger.Info("우선순위를 올림", "job", req.NamespacedName, "from", from, "to", want, "left", left.Round(time.Second).String())
	return next, nil
}

// priorityValue는 WorkloadPriorityClass의 value를 읽는다.
func (r *JobReconciler) priorityValue(ctx context.Context, name string) (int64, error) {
	u := &unstructured.Unstructured{}
	u.SetGroupVersionKind(WorkloadPriorityClassGVK)
	if err := r.Get(ctx, types.NamespacedName{Name: name}, u); err != nil {
		return 0, err
	}
	v, found, err := unstructured.NestedInt64(u.Object, "value")
	if err != nil || !found {
		return 0, fmt.Errorf("WorkloadPriorityClass %s에 value가 없습니다: %v", name, err)
	}
	return v, nil
}

// countRaisedHigh는 namespace에서 controller가 HighClass로 올렸고 아직 끝나지 않은 Job 수다(self는 빼고 센다).
func (r *JobReconciler) countRaisedHigh(ctx context.Context, ns, self string) (int, error) {
	var reader client.Reader = r.Client
	if r.APIReader != nil {
		reader = r.APIReader
	}
	var list batchv1.JobList
	if err := reader.List(ctx, &list, client.InNamespace(ns)); err != nil {
		return 0, err
	}
	n := 0
	for i := range list.Items {
		j := &list.Items[i]
		if j.Name != self && j.Annotations[AnnRaisedTo] == r.Policy.HighClass && !isFinished(j) {
			n++
		}
	}
	return n, nil
}

func isFinished(job *batchv1.Job) bool {
	for _, c := range job.Status.Conditions {
		if (c.Type == batchv1.JobComplete || c.Type == batchv1.JobFailed) && c.Status == corev1.ConditionTrue {
			return true
		}
	}
	return false
}

// SetupWithManager: 마감 annotation이 있는 Job만 watch한다.
func (r *JobReconciler) SetupWithManager(mgr ctrl.Manager) error {
	hasDeadline := predicate.NewPredicateFuncs(func(o client.Object) bool {
		_, ok := o.GetAnnotations()[AnnDeadline]
		return ok
	})
	return ctrl.NewControllerManagedBy(mgr).
		Named("deadline-priority").
		For(&batchv1.Job{}, builder.WithPredicates(hasDeadline)).
		Complete(r)
}
