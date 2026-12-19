"""DESIRE URL Configuration

The `urlpatterns` list routes URLs to views. For more information please see:
    https://docs.djangoproject.com/en/2.1/topics/http/urls/
Examples:
Function views
    1. Add an import:  from my_app import views
    2. Add a URL to urlpatterns:  path('', views.home, name='home')
Class-based views
    1. Add an import:  from other_app.views import Home
    2. Add a URL to urlpatterns:  path('', Home.as_view(), name='home')
Including another URLconf
    1. Import the include() function: from django.urls import include, path
    2. Add a URL to urlpatterns:  path('blog/', include('blog.urls'))
"""
from django.contrib import admin
from django.contrib.staticfiles.urls import staticfiles_urlpatterns
from django.urls import path, include
from django.http import JsonResponse
from django.utils import timezone
from django.views.decorators.cache import never_cache


@never_cache
def healthcheck(request):
    """Return the current health of the Django application."""
    response = JsonResponse(
        {
            "status": "ok",
            "timestamp": timezone.now().isoformat(),
        }
    )

    # Prevent caching by browsers and intermediary caches/CDNs.
    response["Cache-Control"] = "no-store, no-cache, must-revalidate, max-age=0"
    response["Surrogate-Control"] = "no-store"
    response["Pragma"] = "no-cache"
    response["Expires"] = "0"

    return response


urlpatterns = [
    path('', include('alignments.urls')),
    path('alignments/', include('alignments.urls')),
    path('admin/', admin.site.urls),
    path('health/', healthcheck, name="healthcheck"),
]

urlpatterns += staticfiles_urlpatterns()
