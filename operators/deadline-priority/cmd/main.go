// deadline-priority: Job annotation example.com/deadline을 보고 Kueue 우선순위를 올리는 operator
package main

import (
	"flag"
	"os"
	"time"

	"k8s.io/apimachinery/pkg/runtime"
	utilruntime "k8s.io/apimachinery/pkg/util/runtime"
	clientgoscheme "k8s.io/client-go/kubernetes/scheme"
	ctrl "sigs.k8s.io/controller-runtime"
	"sigs.k8s.io/controller-runtime/pkg/healthz"
	"sigs.k8s.io/controller-runtime/pkg/log/zap"
	metricsserver "sigs.k8s.io/controller-runtime/pkg/metrics/server"

	"github.com/gnosia93/k8s-gpu-sched/operators/deadline-priority/internal/controller"
)

func main() {
	var (
		metricsAddr, probeAddr   string
		leaderElect, requireNs   bool
		highWithin, normalWithin time.Duration
		highClass, normalClass   string
		maxHigh                  int
	)
	flag.StringVar(&metricsAddr, "metrics-bind-address", ":8080", "metric 주소(0이면 끔)")
	flag.StringVar(&probeAddr, "health-probe-bind-address", ":8081", "liveness/readiness probe 주소")
	flag.BoolVar(&leaderElect, "leader-elect", false, "replica가 여러 개일 때 leader election을 켬")
	flag.DurationVar(&highWithin, "high-within", 24*time.Hour, "마감까지 이 시간 이하면 high-class로 올림")
	flag.DurationVar(&normalWithin, "normal-within", 72*time.Hour, "마감까지 이 시간 이하면 normal-class로 올림")
	flag.StringVar(&highClass, "high-class", "high", "높은 단계 WorkloadPriorityClass 이름")
	flag.StringVar(&normalClass, "normal-class", "normal", "중간 단계 WorkloadPriorityClass 이름")
	flag.BoolVar(&requireNs, "require-namespace-label", true,
		"namespace label "+controller.LabelNamespaceEnabled+"=true인 곳의 Job만 처리")
	flag.IntVar(&maxHigh, "max-high-per-namespace", 2, "namespace마다 high-class로 올린 진행 중 Job의 최대 수(0이면 제한 없음)")
	opts := zap.Options{}
	opts.BindFlags(flag.CommandLine)
	flag.Parse()
	ctrl.SetLogger(zap.New(zap.UseFlagOptions(&opts)))
	setupLog := ctrl.Log.WithName("setup")

	if highWithin <= 0 || normalWithin < highWithin {
		setupLog.Info("잘못된 시간 기준: 0 < high-within <= normal-within이어야 합니다")
		os.Exit(1)
	}

	scheme := runtime.NewScheme()
	utilruntime.Must(clientgoscheme.AddToScheme(scheme))

	mgr, err := ctrl.NewManager(ctrl.GetConfigOrDie(), ctrl.Options{
		Scheme:                 scheme,
		Metrics:                metricsserver.Options{BindAddress: metricsAddr},
		HealthProbeBindAddress: probeAddr,
		LeaderElection:         leaderElect,
		LeaderElectionID:       "deadline-priority.example.com",
	})
	if err != nil {
		setupLog.Error(err, "manager를 만들 수 없음")
		os.Exit(1)
	}

	r := &controller.JobReconciler{
		Client:    mgr.GetClient(),
		APIReader: mgr.GetAPIReader(),
		Recorder:  mgr.GetEventRecorder("deadline-priority"),
		Policy: controller.Policy{
			HighWithin: highWithin, NormalWithin: normalWithin,
			HighClass: highClass, NormalClass: normalClass,
		},
		RequireNamespaceLabel: requireNs,
		MaxHighPerNamespace:   maxHigh,
	}
	if err := r.SetupWithManager(mgr); err != nil {
		setupLog.Error(err, "controller를 등록할 수 없음")
		os.Exit(1)
	}
	utilruntime.Must(mgr.AddHealthzCheck("healthz", healthz.Ping))
	utilruntime.Must(mgr.AddReadyzCheck("readyz", healthz.Ping))

	setupLog.Info("시작", "highWithin", highWithin, "normalWithin", normalWithin,
		"highClass", highClass, "normalClass", normalClass,
		"requireNamespaceLabel", requireNs, "maxHighPerNamespace", maxHigh)
	if err := mgr.Start(ctrl.SetupSignalHandler()); err != nil {
		setupLog.Error(err, "manager 실행 실패")
		os.Exit(1)
	}
}
