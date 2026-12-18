from django.shortcuts import render


def index(request):
    from django.conf import settings
    return render(request, 'alignments/index.html',
                  {'app_prefix': getattr(settings, 'APP_PREFIX', '')})
